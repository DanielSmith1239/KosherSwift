#!/usr/bin/env bash
# Runs the KosherJava side of KosherJavaParityTests.swift. Needs git and a JDK (11+).
#   Tests/KosherJavaParity/run.sh
# Both parity classes run against KosherJava 3.1.0.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

run() { # tag, test class
	[ -d "$WORK/$1" ] || git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$1" https://github.com/KosherJava/zmanim "$WORK/$1"
	mkdir -p "$WORK/$1-classes"
	javac -nowarn -encoding UTF-8 -d "$WORK/$1-classes" $(find "$WORK/$1/src/main/java" -name '*.java') "$HERE/$2.java"
	echo "== $2 (KosherJava $1)"
	java -cp "$WORK/$1-classes" "$2"
}

# Pin the JVM default time zone like the Swift tests' device zone; the 2.5.0 formatter run below reads it
export TZ=America/New_York
run 3.1.0 KosherJavaParity
run 3.1.0 KosherJavaYerushalmiParity

# HebrewDateFormatterTests.swift reads KosherJava 2.5.0's formatter output from HebrewDateFormatterGolden.txt.
# Still 2.5.0: 3.x writes Shushan Purim as "שושן פורים" (2.5.0: "פורים שושן"), which KosherSwift doesn't do yet.
echo "== HebrewDateFormatterGolden (KosherJava 2.5.0)"
git -c advice.detachedHead=false clone --quiet --depth 1 --branch 2.5.0 https://github.com/KosherJava/zmanim "$WORK/2.5.0"
mkdir -p "$WORK/2.5.0-classes"
javac -nowarn -encoding UTF-8 -d "$WORK/2.5.0-classes" $(find "$WORK/2.5.0/src/main/java" -name '*.java')
javac -nowarn -encoding UTF-8 -cp "$WORK/2.5.0-classes" -d "$WORK/2.5.0-classes" "$HERE/HebrewDateFormatterGolden.java"
java -Dfile.encoding=UTF-8 -Dsun.stdout.encoding=UTF-8 -Dstdout.encoding=UTF-8 -Duser.language=en -Duser.country=US -cp "$WORK/2.5.0-classes" HebrewDateFormatterGolden > "$WORK/golden.txt"
diff "$HERE/../KosherSwiftTests/KosherJava/HebrewDateFormatterGolden.txt" "$WORK/golden.txt"
echo "$(wc -l < "$WORK/golden.txt") rows match HebrewDateFormatterGolden.txt"
