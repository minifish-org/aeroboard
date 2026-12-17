//! One private file per match. The worker is the only writer in this app.
//! An advisory directory lock and comparison against the last loaded value
//! also prevent two local app instances from silently replacing each other.
use crate::{
    ai::Level,
    game::{Match, MatchId},
    pairing::sha256,
    rules::Side,
};
use anyhow::{Context, Result, ensure};
use serde::{Deserialize, Serialize};
use std::{
    fs::{self, File},
    io::{Read, Write},
    path::{Path, PathBuf},
    time::SystemTime,
};
use tempfile::NamedTempFile;

const FORMAT: u16 = 1;
const LIMIT: u64 = 64 * 1024;

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Disk {
    format: u16,
    data: Match,
    checksum: [u8; 32],
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Summary {
    pub id: MatchId,
    pub us: Side,
    pub level: Option<Level>,
    pub branch: bool,
    pub scores: (u32, u32),
    pub seq: u16,
    pub finished: bool,
}

impl From<&Match> for Summary {
    fn from(m: &Match) -> Self {
        let b = m.board();
        Self {
            id: m.setup().id,
            us: m.us(),
            level: m.level(),
            branch: m.branch_source().is_some(),
            scores: (b.score(Side::Black), b.score(Side::White)),
            seq: m.stamp().seq,
            finished: b.finished(),
        }
    }
}

#[derive(Clone, Default, Debug, PartialEq, Eq)]
pub struct Library {
    pub entries: Vec<Summary>,
    pub damaged: usize,
}

pub struct Store(PathBuf);

impl Store {
    pub fn new(path: impl Into<PathBuf>) -> Self {
        Self(path.into())
    }

    fn path(&self, id: MatchId) -> PathBuf {
        self.0.join(format!("{}.json", hex::encode(id)))
    }

    pub fn load(&self, id: MatchId) -> Result<Match> {
        let mut bytes = Vec::new();
        File::open(self.path(id))?
            .take(LIMIT + 1)
            .read_to_end(&mut bytes)?;
        ensure!(bytes.len() as u64 <= LIMIT, "Save too large");
        let disk: Disk = serde_json::from_slice(&bytes).context("Damaged or incompatible save")?;
        ensure!(disk.format == FORMAT, "Unsupported save version");
        ensure!(disk.data.setup().id == id, "Wrong match file");
        ensure!(
            disk.checksum == sha256(&serde_json::to_vec(&disk.data)?),
            "Damaged save"
        );
        disk.data.validate()?;
        Ok(disk.data)
    }

    pub fn list(&self) -> Result<Library> {
        if !self.0.try_exists()? {
            return Ok(Library::default());
        }
        let mut entries = vec![];
        let mut damaged = 0;
        for entry in fs::read_dir(&self.0)? {
            let entry = entry?;
            let path = entry.path();
            if path.extension() != Some("json".as_ref()) {
                continue;
            }
            match id_from_path(&path).and_then(|id| self.load(id)) {
                Ok(game) => entries.push((
                    entry
                        .metadata()?
                        .modified()
                        .unwrap_or(SystemTime::UNIX_EPOCH),
                    Summary::from(&game),
                )),
                Err(_) => damaged += 1,
            }
        }
        entries.sort_by_key(|(time, s)| std::cmp::Reverse((*time, s.id)));
        Ok(Library {
            entries: entries.into_iter().map(|(_, s)| s).collect(),
            damaged,
        })
    }

    pub fn create(&self, game: &Match) -> Result<()> {
        self.write(None, game)
    }

    /// The caller can send the returned receipt only after the durable write.
    pub fn update<T>(
        &self,
        current: &mut Match,
        change: impl FnOnce(&mut Match) -> Result<T>,
    ) -> Result<T> {
        let mut next = current.clone();
        let output = change(&mut next)?;
        if &next != current {
            self.write(Some(current), &next)?;
            *current = next;
        }
        Ok(output)
    }

    fn write(&self, before: Option<&Match>, next: &Match) -> Result<()> {
        next.validate()?;
        fs::create_dir_all(&self.0)?;
        let lock = File::options()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(self.0.join(".writer"))?;
        lock.try_lock().context("Another instance is saving")?;
        let id = next.setup().id;
        let path = self.path(id);
        if let Some(old) = before {
            ensure!(
                old.setup() == next.setup() && next.log().starts_with(old.log()),
                "Cannot replace history"
            );
            ensure!(
                &self.load(id)? == old,
                "Save changed on disk. Resume again."
            );
        } else {
            ensure!(!path.try_exists()?, "Save already exists");
        }
        let checksum = sha256(&serde_json::to_vec(next)?);
        let envelope = Disk {
            format: FORMAT,
            data: next.clone(),
            checksum,
        };
        let bytes = serde_json::to_vec(&envelope)?;
        ensure!(bytes.len() as u64 <= LIMIT, "Save too large");
        // Same-volume temporary file, mode 0600 on Unix. Flush before atomic
        // replacement. A partial write or failed rename leaves the old file.
        let mut temp = NamedTempFile::new_in(&self.0)?;
        temp.write_all(&bytes)?;
        temp.as_file().sync_all()?;
        if before.is_some() {
            temp.persist(&path)?;
        } else {
            temp.persist_noclobber(&path)?;
        }
        #[cfg(unix)]
        File::open(&self.0)?.sync_all()?;
        Ok(())
    }
}

fn id_from_path(path: &Path) -> Result<MatchId> {
    let stem = path
        .file_stem()
        .and_then(|s| s.to_str())
        .context("Invalid save name")?;
    let mut id = [0; 16];
    hex::decode_to_slice(stem, &mut id)?;
    Ok(id)
}
