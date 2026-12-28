# modules: more files

`use DIRECTORY.FILE` reads `DIRECTORY/FILE.rux` of the program or of the standard library (`use zig.array_list`).
Only what is marked `export` or `pub` is seen, as `FILE::name`. A module has no `cap` of its own, and its regions are
private. It takes the regions of the program as region parameters.

`rul guide packages` is for code with its own capabilities. The function headers of the standard library are in
`doc/design/rux-stdlib.md`.
