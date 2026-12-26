/* See LICENSE file for copyright and license details. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/statvfs.h>

#include "../slstatus.h"
#include "../util.h"

static const char *
resolve_disk_path(const char *path)
{
	const char *home;

	if (path && path[0] != '\0')
		return path;
	home = getenv("HOME");
	return (home && home[0] != '\0') ? home : "/";
}

const char *
disk_free(const char *path)
{
	struct statvfs fs;

	path = resolve_disk_path(path);
	if (statvfs(path, &fs) < 0) {
		warn("statvfs '%s':", path);
		return NULL;
	}

	return fmt_human((uintmax_t)fs.f_frsize * (uintmax_t)fs.f_bavail, 1024);
}

const char *
disk_perc(const char *path)
{
	struct statvfs fs;

	path = resolve_disk_path(path);
	if (statvfs(path, &fs) < 0) {
		warn("statvfs '%s':", path);
		return NULL;
	}

	if (fs.f_blocks == 0)
		return NULL;

	return bprintf("%d", (int)(100 *
	               (1 - ((double)fs.f_bavail / (double)fs.f_blocks))));
}

const char *
disk_total(const char *path)
{
	struct statvfs fs;

	path = resolve_disk_path(path);
	if (statvfs(path, &fs) < 0) {
		warn("statvfs '%s':", path);
		return NULL;
	}

	return fmt_human((uintmax_t)fs.f_frsize * (uintmax_t)fs.f_blocks, 1024);
}

const char *
disk_used(const char *path)
{
	struct statvfs fs;

	path = resolve_disk_path(path);
	if (statvfs(path, &fs) < 0) {
		warn("statvfs '%s':", path);
		return NULL;
	}

	return fmt_human((uintmax_t)fs.f_frsize * (uintmax_t)(fs.f_blocks - fs.f_bfree), 1024);
}
