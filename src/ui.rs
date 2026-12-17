use nsh_core::prelude::*;

#[component]
pub fn App() -> impl IntoElement {
    #[cfg(target_os = "macos")]
    {
        use nsh_core::{
            desktop::WindowAttributes,
            element::desktop::{OpenChange, quit, window as desktop_window},
        };
        let mut attributes = WindowAttributes::default();
        attributes.min_size = Some(Some(Size::new(px(370.0), px(575.0))));
        desktop_window()
            .id("match")
            .title("AeroBoard")
            .default_size(Size::new(px(548.), px(748.)))
            .attributes(attributes)
            .on_open_change(|change: &OpenChange| {
                if !change.open {
                    quit();
                }
            })
            .content(screen)
    }
    #[cfg(target_os = "ios")]
    screen()
}

fn screen() -> impl IntoElement {
    view()
        .flex_1()
        .items_center()
        .justify_center()
        .bg(rgb(0xfaf7ee))
        .child(
            text("AeroBoard")
                .text_size(px(34.))
                .text_color(rgb(0x16384c)),
        )
}
