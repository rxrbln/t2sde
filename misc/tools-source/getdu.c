/*
 * --- T2-COPYRIGHT-BEGIN ---
 * t2/misc/tools-source/getdu.c
 * Copyright (C) 2004 - 2025 The T2 SDE Project
 * Copyright (C) 1998 - 2003 ROCK Linux Project
 * SPDX-License-Identifier: GPL-2.0
 * --- T2-COPYRIGHT-END ---
 */

#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <inttypes.h>
#include <limits.h>

#ifndef PATH_MAX
/*
 * Some systems (e.g. GNU Hurd) do not have the concept of PATH_MAX.
 *
 * Set it manually in such case, the implementation is unsafe anyway.
 * (TODO: Safe implementation of getdu parsing)
 */
#define PATH_MAX 4096
#endif

int main(int argc, char ** argv) {
	uint64_t size=0;
	struct stat st;
	char buf[PATH_MAX], *fn, *n;
	if (argc > 1) chdir(argv[1]);
	/* "pkg: file name" lines, the file name may contain spaces */
	while ( fgets(buf, sizeof(buf), stdin) != NULL ) {
		if ( (fn = strchr(buf, ' ')) == NULL ) continue;
		if ( (n = strchr(++fn, '\n')) != NULL ) *n = '\0';
		if ( lstat(fn,&st) ) continue;
		if ( S_ISREG(st.st_mode) ) size+=st.st_size;
		else size+=512; /* Every file has ~512 bytes metadata */
	}
	printf("%.2f MB\n",size/1048576.0);
	return 0;
}
