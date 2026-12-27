// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once

#include <stdbool.h>

// The host's questions about web pages ({"ask": n, "method": "page",
// "params": {"page", "do", …}}, see host/desktop's AppPage.kt): takes the
// line if it is one and answers later through scancore_java_send. From any
// thread.
bool scancore_pages_take(const char *line);
