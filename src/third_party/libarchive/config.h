/*
 * SCANCORE's settings for libarchive, for every system it is built on
 * (Windows with MSVC, macOS, iOS, Linux and Android). Only what reads RAR,
 * 7z and tar is here, and SCANCORE hands it the file itself, so nothing
 * that writes files or asks about them is wanted.
 */
#ifndef SCANCORE_LIBARCHIVE_CONFIG_H
#define SCANCORE_LIBARCHIVE_CONFIG_H

#include "scancore_names.h"

#include <stdint.h>

#define HAVE_INTTYPES_H 1
#define HAVE_STDINT_H 1
#define HAVE_ERRNO_H 1
#define HAVE_FCNTL_H 1
#define HAVE_LIMITS_H 1
#define HAVE_STDLIB_H 1
#define HAVE_STRING_H 1
#define HAVE_SYS_STAT_H 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_TIME_H 1
#define HAVE_WCHAR_H 1

#define HAVE_INT16_T 1
#define HAVE_INT32_T 1
#define HAVE_INT64_T 1
#define HAVE_INTMAX_T 1
#define HAVE_UINT8_T 1
#define HAVE_UINT16_T 1
#define HAVE_UINT32_T 1
#define HAVE_UINT64_T 1
#define HAVE_UINTMAX_T 1

#define HAVE_DECL_INT32_MAX 1
#define HAVE_DECL_INT32_MIN 1
#define HAVE_DECL_INT64_MAX 1
#define HAVE_DECL_INT64_MIN 1
#define HAVE_DECL_INTMAX_MAX 1
#define HAVE_DECL_INTMAX_MIN 1
#define HAVE_DECL_SIZE_MAX 1
#define HAVE_DECL_UINT32_MAX 1
#define HAVE_DECL_UINT64_MAX 1
#define HAVE_DECL_UINT64_MIN 1
#define HAVE_DECL_UINTMAX_MAX 1

#define HAVE_EILSEQ 1
#define HAVE_MBRTOWC 1
#define HAVE_WCRTOMB 1
#define HAVE_WCSLEN 1
#define HAVE_WCTOMB 1
#define HAVE_WMEMCMP 1
#define HAVE_WMEMCPY 1
#define HAVE_WMEMMOVE 1

/* 7z compresses with LZMA; the decoder is in ../liblzma. */
#define HAVE_LZMA_H 1

#if defined(_WIN32)
#define HAVE_LOCALTIME_S 1
#define HAVE_SYS_UTIME_H 1
#if !defined(_SSIZE_T_DEFINED) && !defined(__MINGW32__)
#include <basetsd.h>
typedef SSIZE_T ssize_t;
#define _SSIZE_T_DEFINED
#endif
#if !defined(__MINGW32__)
typedef unsigned short mode_t;
typedef int pid_t;
typedef int64_t id_t;
typedef int uid_t;
typedef int gid_t;
#endif
#else
#define HAVE_DECL_SSIZE_MAX 1
#define HAVE_FCNTL 1
#define HAVE_LOCALTIME_R 1
#define HAVE_MKSTEMP 1
#define HAVE_PTHREAD_H 1
#define HAVE_SYS_TIME_H 1
#define HAVE_UNISTD_H 1
#if !defined(__ANDROID__)
/* The locale's character set: names in the archive come out as UTF-8. */
#define HAVE_LANGINFO_H 1
#define HAVE_NL_LANGINFO 1
#endif
#if defined(__APPLE__)
#define HAVE_ARC4RANDOM_BUF 1
#define HAVE_EFTYPE 1
#endif
#endif

#define VERSION "3.8.12"

#endif
