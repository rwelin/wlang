# Maintaining the tutorial

`make tutorial-check` (part of `make check`) runs
[`check.sh`](check.sh), which takes a few seconds and checks two things:

- **Transcripts.** Each `examples/NN-name/X.out` is a transcript: its
  lines starting with `$ ` are shell commands, and the other lines are
  what they write, standard output and standard error together, with
  `[exit status N]` after a command that exits with N ≠ 0. `check.sh`
  runs each command with w1 in a fresh copy of the chapter's example
  directory and compares ([`tools/transcripts.sh`](../../tools/transcripts.sh),
  which runs w1's golden tests too). Every `.w` file and program directory of a
  chapter must be run by one of its transcripts.
- **Markdown.** A line `<!-- example: NN-name/X.w -->` must be followed
  by a code block whose content is exactly that file, and
  `<!-- output: NN-name/X.out -->` by the transcript. So the prose can't
  show code or output that differs from what the compiler does.

After changing an example, or the compiler, run
`sh docs/tutorial/check.sh --update`: it rewrites the transcripts (only
the command lines are input) and the blocks in the Markdown, so that
`git diff` shows what changed. To add an example, write the `.w` file
and a `.out` file with its command lines, add the two markers with empty
code blocks to the chapter, and run `--update`.

Only interpreter commands belong in transcripts, to keep the check
fast. Chapter 14 shows builds with the C and native targets in blocks
that are not checked; check them by hand when the backends change.

The solutions to the exercises are examples like any other: each is a
file `examples/NN-name/ex_*.w` with its transcript, shown in
[solutions.md](solutions.md).

The tutorial must agree with the [specification](../spec.md), the
[std reference](../std/README.md) and the repository's README. When a
user-visible feature changes, update the chapters that teach it.
