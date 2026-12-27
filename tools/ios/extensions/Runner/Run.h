// SPDX-License-Identifier: GPL-2.0-or-later
// Java with SCANCORE's extension host inside the app on iPhone and iPad.
// src/extensions/AppleHost.cpp opens this framework where the app has it and
// calls the three functions below.
#pragma once

#include <stdint.h>

// A line of JSON from the host, on one of its threads. Null once it is over,
// which no other line follows.
typedef void (*ScancoreSaid)(const char *line, void *context);

// Starts Java and `mainClass` (with slashes) in it and waits until that asks
// for its first line: some seconds. Returns null, or why it did not start.
// Once in the app's life: Java neither ends nor starts again in a process, so
// a second call answers as the first did.
const char *scancore_java_start(const char *library, const char *mainClass, const char *const *options, int optionCount,
                                const char *const *arguments, int argumentCount, ScancoreSaid said, void *context);

// A line for the host; from any thread, returns at once.
void scancore_java_send(const char *line);

// What memory this process uses and could still get, in bytes (0: the system
// does not say, as in the simulator).
void scancore_java_memory(uint64_t *used, uint64_t *left);
