#!/usr/bin/env perl
# swiftscan.pl REGEX FILE...: prints FILE:LINE:MATCH for every match of REGEX in the Swift code of each file,
# with comments and string contents blanked first (multi-line and raw strings, nested block comments,
# interpolation), so matching ignores whitespace layout but never reads text inside a string or comment.
use strict;
use warnings;

my $re = shift @ARGV;
my $hits = 0;

sub strip {
    my @c = split //, shift;
    my @o = @c;
    my $n = @c;
    my $blank = sub {
        my ($from, $to) = @_;
        for my $k ($from .. $to - 1) { $o[$k] = ' ' if $o[$k] ne "\n" }
    };
    my $string;
    my $interp = sub {
        my $p = shift;
        my $depth = 1;
        while ($p < $n && $depth > 0) {
            if ($c[$p] eq '(') { $depth++ }
            elsif ($c[$p] eq ')') { $depth-- }
            elsif ($c[$p] eq '"') { $p = $string->($p + 1, 0, 0); next }
            $p++;
        }
        return $p;
    };
    $string = sub {
        my ($p, $h, $triple) = @_;
        my $close = ($triple ? '"""' : '"') . ('#' x $h);
        my $esc = '\\' . ('#' x $h);
        while ($p < $n) {
            my $rest = join '', @c[$p .. ($p + length($close) > $n ? $n - 1 : $p + length($close) - 1)];
            my $e = join '', @c[$p .. ($p + length($esc) > $n ? $n - 1 : $p + length($esc) - 1)];
            if ($e eq $esc) {
                $p += length($esc);
                if ($p < $n && $c[$p] eq '(') { $p = $interp->($p + 1) } else { $p++ }
                next;
            }
            return $p + length($close) if $rest eq $close;
            return $p if !$triple && $c[$p] eq "\n";
            $p++;
        }
        return $p;
    };
    my $i = 0;
    while ($i < $n) {
        my $ch = $c[$i];
        my $nx = $i + 1 < $n ? $c[$i + 1] : '';
        if ($ch eq '/' && $nx eq '/') {
            my $j = $i;
            $j++ while $j < $n && $c[$j] ne "\n";
            $blank->($i, $j);
            $i = $j;
        } elsif ($ch eq '/' && $nx eq '*') {
            my ($j, $depth) = ($i + 2, 1);
            while ($j < $n && $depth > 0) {
                if ($c[$j] eq '/' && $j + 1 < $n && $c[$j + 1] eq '*') { $depth++; $j += 2 }
                elsif ($c[$j] eq '*' && $j + 1 < $n && $c[$j + 1] eq '/') { $depth--; $j += 2 }
                else { $j++ }
            }
            $blank->($i, $j);
            $i = $j;
        } elsif ($ch eq '"' || $ch eq '#') {
            my $h = 0;
            $h++ while $i + $h < $n && $c[$i + $h] eq '#';
            if ($i + $h < $n && $c[$i + $h] eq '"') {
                my $q = $i + $h;
                my $triple = ($q + 2 < $n && $c[$q + 1] eq '"' && $c[$q + 2] eq '"') ? 1 : 0;
                my $start = $q + ($triple ? 3 : 1);
                my $end = $string->($start, $h, $triple);
                $blank->($start, $end);
                $i = $end;
            } else {
                $i += $h || 1;
            }
        } else {
            $i++;
        }
    }
    return join '', @o;
}

for my $file (@ARGV) {
    open my $fh, '<', $file or die "$file: $!";
    local $/;
    my $code = strip(<$fh>);
    close $fh;
    while ($code =~ /$re/g) {
        my $line = 1 + (substr($code, 0, $-[0]) =~ tr/\n//);
        (my $text = $&) =~ s/\s+/ /g;
        print "$file:$line:$text\n";
        $hits++;
    }
}
exit($hits ? 1 : 0);
