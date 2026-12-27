// SPDX-License-Identifier: GPL-2.0-or-later
// Pictures and text for the host's Java (host/ios, Native.java), done by the
// system: Java on iPhone and iPad has no java.desktop.
#pragma once

#include <jni.h>

// Gives the class its functions. False when it is not on the class path.
int scancore_pictures_register(JNIEnv *env);
