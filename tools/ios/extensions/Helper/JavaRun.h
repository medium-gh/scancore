// SPDX-License-Identifier: GPL-2.0-or-later
// Starts Java inside this process and runs a class's main method.
#pragma once

#include <stdint.h>

// Loads Java from `library`, makes the virtual machine with `options` and
// calls main of `mainClass` (with slashes). Blocks until main returns, so it
// needs a thread of its own. `made` is called once Java stands, before main.
// Returns 0, or a number that tells where it failed (the text goes to stderr).
int scancore_run_java(const char *library, const char *mainClass, const char *const *options, int optionCount,
                   const char *const *arguments, int argumentCount, void (*made)(void));

// The memory the system charges this process with, and the most it has been.
uint64_t scancore_footprint(void);
uint64_t scancore_footprint_peak(void);

// What the system would still give (0 where it does not say).
uint64_t scancore_memory_left(void);

// Memory of our own (not code from a file) that may be executed: a phone
// refuses it, so there must be none. In bytes.
uint64_t scancore_executable_memory(void);
