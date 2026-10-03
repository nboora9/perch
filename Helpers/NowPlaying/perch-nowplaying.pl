# Loads Perch's Now Playing library into this (entitled) system perl and runs it.
# Usage: /usr/bin/perl perch-nowplaying.pl /path/to/libPerchNowPlaying.dylib
use strict;
use DynaLoader;
my $lib = DynaLoader::dl_load_file($ARGV[0], 0) or die "load failed: " . DynaLoader::dl_error() . "\n";
my $sym = DynaLoader::dl_find_symbol($lib, "perch_stream") or die "perch_stream not found\n";
my $run = DynaLoader::dl_install_xsub("main::perch_stream", $sym);
&$run();
