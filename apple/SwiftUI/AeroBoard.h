#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct ABGame ABGame;
// Rust copies the block and calls it serially on the game worker. The byte
// slice is valid only during the call. Decode before dispatching to SwiftUI.
typedef void (^ABUpdate)(const uint8_t * _Nonnull bytes, size_t count);

ABGame * _Nullable ab_start(const char * _Nonnull directory, ABUpdate _Nonnull update);
// Only the main actor uses this handle. Text is borrowed for one call. A
// successful send queues an intent, never bypassing the worker's validation.
bool ab_send(ABGame * _Nonnull game, const char * _Nonnull command,
             const char * _Nonnull argument, uint8_t square);
// Consumes the handle. A final callback may already be in flight.
void ab_stop(ABGame * _Nonnull game);
