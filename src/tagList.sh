## The tag link list: every link in a library's tags folder, kept in a file so
## that finding a few doesn't mean reading them all - see REQ-22 in
## docs/requirements.md
##
## The tags folder is always the truth. The list is checked against it at every
## use, so nothing that changes tags has to update it.

## The list, in the library's .tmp folder
declare -g _silTagListFile="tagLinks.list"

## Links read from the tags folder, rather than the list, before the list is
## saved again. Rereading fewer than this is quicker than saving
declare -g _silTagListSave=200

#######################################
# Path of the library's tag link list.
# Globals:
#   SIL_LIBRARY, _silTagListFile
# Outputs:
#   Path to STDOUT
#######################################
function tagListFile {
    printf '%s\n' "$SIL_LIBRARY/.tmp/$_silTagListFile"
}

#######################################
# Search the tag link list, first bringing it up to date. Adding, removing or
# renaming anything in a folder changes the folder's own time, so each folder
# is asked for that, and only those that differ from the list are read again.
# With no list, or a damaged one, every folder is read.
#
# Over a network nearly all the time goes in waiting for replies, so with many
# folders or links to read, four processes ask at once. They only fill the system's cache, from
# which this then reads.
#
# The list holds records ending in a null, as names made by hand may hold
# anything else:
#   F<inode>:<change time> <folder>  - a folder, its path starting with '/'
#                                      ('' for the tags folder), and the state
#                                      it was read in
#   S<name>                          - a folder in it
#   L<name>/<target>                 - a link in it
#   E                                - the end; without it, the list is damaged
# Globals:
#   SIL_LIBRARY, _silTagListSave
# Arguments:
#   $1 - What to list:
#        'files'   - links to the stored files named on STDIN, one per line
#        'links'   - every link
#        'stored'  - links to any stored file
#        'folders' - links to anything but a stored file (LINK and SEEALSO),
#                    outside the date tag
#        'tags'    - every tag folder, outside the date tag
#        'newer'   - the first folder changed since the file $2 was
#   $2 - File to compare times with, for 'newer'
# Inputs:
#   File names, for 'files'
# Outputs:
#   '<link path><TAB><target>' lines for links, or a folder's path, to STDOUT.
#   Paths are physical, and broken links are included
# Returns:
#   0 on success, 1 if there is no tags folder
#######################################
function tagListSearch {
    local root
    root="$(realpath -e -- "$SIL_LIBRARY/tags" 2> /dev/null)" || return 1
    perl -MTime::HiRes=lstat,stat -e '
        use strict;
        my ($root, $list, $save, $dateTag, $mode, $ref) = @ARGV;
        my (%state, %subs, %links);

        ## Read the list, dropping it all if it has no proper end
        local $/ = "\0";
        if (open(my $in, "<", $list)) {
            my ($dir, $ended);
            if ((<$in> // "") eq "SIL tag links 1\0") {
                while (my $rec = <$in>) {
                    chomp $rec;
                    my $type = substr($rec, 0, 1, "");
                    if ($type eq "L") { push @{$links{$dir}}, $rec }
                    elsif ($type eq "S") { push @{$subs{$dir}}, $rec }
                    elsif ($type eq "F") { (my $was, $dir) = split / /, $rec, 2; $state{$dir} = $was }
                    elsif ($type eq "E") { $ended = 1 }
                }
            }
            if (!$ended) { %state = %subs = %links = () }
        }

        sub stateOf {
            my @s = lstat($root . $_[0]);
            return @s && -d _ ? (sprintf("%d:%.6f", @s[1, 10]), $s[10], $s[9]) : ();
        }
        sub namesIn {
            opendir(my $dh, $root . $_[0]) or return;
            return grep { $_ ne "." && $_ ne ".." } readdir $dh;
        }
        ## Run a sub for each number below a count, shared among helpers
        sub share {
            my ($count, $do) = @_;
            return if $count < 16;
            my @helpers;
            for my $n (0 .. 3) {
                my $pid = fork // last;
                if ($pid) { push @helpers, $pid; next }
                for (my $i = $n; $i < $count; $i += 4) { $do->($i) }
                exit;
            }
            waitpid $_, 0 for @helpers;
        }

        ## Down the tree, a level at a time
        my $refTime = $mode eq "newer" ? (stat $ref)[9] // 0 : 0;
        my ($tmp, $out, $now, %found);
        my $read = 0;
        my @level = ("");
        while (@level) {
            share(scalar @level, sub {
                my $dir = $level[$_[0]];
                my ($is) = stateOf($dir) or return;
                namesIn($dir) if $is ne ($state{$dir} // "");
            });
            my (%names, @entries);
            for my $dir (@level) {
                my ($is, $ctime, $mtime) = stateOf($dir) or next;
                $found{$dir} = 1;
                if ($mode eq "newer" && $mtime > $refTime) {
                    print "$root$dir\n";
                    unlink $tmp if $out;
                    exit;
                }
                next if $is eq ($state{$dir} // "");
                if (!$out) {
                    ## A new file tells the time by the clock that dates folders,
                    ## which may be a server that differs from this machine
                    mkdir $list =~ s|/[^/]*$||r;
                    $tmp = $list =~ s|[^/]*$|sil.tagLinks.$$|r;
                    open($out, ">", $tmp) or $out = undef;
                    $now = $out ? (stat $out)[10] : 0;
                }
                my @names = sort(namesIn($dir));
                ## A folder changed again within the same tick of the clock would
                ## look unchanged, so one changed just now is read again next time
                $state{$dir} = $ctime < $now - 2 ? $is : "0";
                $names{$dir} = \@names;
                push @entries, map { "$root$dir/$_" } @names;
            }
            share(scalar @entries, sub { readlink $entries[$_[0]] });
            my @next;
            for my $dir (@level) {
                next if !$found{$dir};
                if ($names{$dir}) {
                    ($subs{$dir}, $links{$dir}) = ([], []);
                    for my $name (@{$names{$dir}}) {
                        my $target = readlink "$root$dir/$name";
                        if (defined $target) { push @{$links{$dir}}, "$name/$target" }
                        elsif (-d "$root$dir/$name") { push @{$subs{$dir}}, $name }
                    }
                    $read += 1 + @{$links{$dir}};
                }
                push @next, map { "$dir/$_" } @{$subs{$dir} // []};
            }
            @level = @next;
        }

        if ($out) {
            my $saved;
            if ($read >= $save || ! -e $list) {
                print $out "SIL tag links 1\0";
                for my $dir (sort keys %found) {
                    print $out "F$state{$dir} $dir\0", map({ "S$_\0" } @{$subs{$dir} // []}),
                        map({ "L$_\0" } @{$links{$dir} // []});
                }
                print $out "E\0";
                $saved = close($out) && rename($tmp, $list);
            }
            unlink $tmp if !$saved;
        }

        exit if $mode eq "newer";
        my %want;
        if ($mode eq "files") {
            local $/ = "\n";
            while (my $name = <STDIN>) { chomp $name; $want{$name} = 1 }
        }
        for my $dir (sort keys %found) {
            next if $mode =~ /^(folders|tags)$/ && "$dir/" =~ m{^/\Q$dateTag\E/};
            if ($mode eq "tags") {
                print "$root$dir\n" if $dir ne "";
                next;
            }
            for my $link (@{$links{$dir} // []}) {
                my $file = substr($link, rindex($link, "/") + 1);
                my $stored = $file =~ /^[0-9a-f]{40}\.[a-z0-9]+$/;
                next if $mode eq "files" && !$want{$file}
                    || $mode eq "stored" && !$stored || $mode eq "folders" && $stored;
                my ($name, $target) = split m|/|, $link, 2;
                print "$root$dir/$name\t$target\n";
            }
        }' -- "$root" "$(tagListFile)" "$_silTagListSave" "$_silDateTag" "$@"
}

#######################################
# Test whether the tag link list, brought up to date, has the links that are in
# the tags folder. It could only differ if a folder changed without its change
# time doing so, eg on a faulty network drive. Reads every link.
# Globals:
#   SIL_LIBRARY
# Returns:
#   0 if they are the same, 1 otherwise
#######################################
function tagListCorrect {
    local root
    root="$(realpath -- "$SIL_LIBRARY/tags")"
    [[ "$(tagListSearch links | LC_ALL=C sort)" \
        == "$(find "$root" -type l -printf '%p\t%l\n' | LC_ALL=C sort)" ]]
}
