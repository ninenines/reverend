---
name: reverend
description: >
  Run a local reverend review: start reverend on the checkouts
  to review, wait for the user's line comments, answer them,
  and leave reverend running until they ask for the fixups.
argument-hint: project
disable-model-invocation: true
---

Review a local branch in reverend. The user comments on lines.
You answer those comments. You do not review the diff yourself
while reverend is up.

When the set of checkouts is not already named, ask which
ones with `ask_user_question` and wait. One option per
checkout, and one option for all of them. Run git with
`git -C` on the checkout a comment names.

## Start

The reverend checkout is the directory that contains
`src/reverend_app.erl`. Use the current workspace when that
file is here. Otherwise ask for the checkout path. Paths
below are relative to that checkout.

Point reverend at the checkouts to review and leave it
running. One process shows every checkout in the list.

Create a new comments file for this invocation with `mktemp`,
and do not reuse a previous one. In `config/sys.config` and
in `_rel/reverend_release/releases/1/sys.config`, set `repos`
to a list of `{Name, AbsPath}` pairs and `comments_file` to
that temporary path. `Name` is a short atom such as
`cowboy` or `cowlib`. Do not set `repo`. Do not commit
`sys.config`. Tell the user the path. The file receives
terms when the first comment is saved.

`make run` needs a terminal and exits. Start
`_rel/reverend_release/bin/reverend_release foreground`.
If that release is missing, build it with
`make -C <checkout> -j1 rel` first.
It listens on http://127.0.0.1:8080/. Tell the user that URL
and the comments path.

Leave it running while they comment and while you answer.
Stop it when they ask you to do the fixups, or when they
tell you to stop. Do not stop just because they finished
commenting.

## Feedback

When they say the review is finished, read the comments file.
Leave reverend running. Each term is
`{Name, Revision, Path, Line, Text}`. `Name` is the checkout.
Skip a leading coding header. The comments file is the review.
Do not look for a GitHub pull request and do not check CI.
Do not change code in this step.

Answer each comment. Start with a short description, a few
words or a token from the code such as a function or test
name, then `: `, then bold `Agree` (full agreement),
`Disagree` (full disagreement), or `Discuss`.

A later comment that retracts an earlier one replaces it.
"Looks fine" and "OK" are not comments.

If a followup tells you to ask questions, ask them for the
points still in discussion. A `Discuss` point that reached
agreement becomes `Resolved`. Repeat the feedback with the
changes that followed the discussion.

## Fixups

When they tell you to do the agreed points, stop reverend
first. Then follow the usual development instructions.
One unsigned fixup commit per agreed point. Disagree points
stay unchanged. Discuss points wait.

The fixup targets the commit the comment was on:

`git -C <checkout> commit --fixup=<revision> --no-gpg-sign`

Do not target HEAD when HEAD is already a fixup. Do not push.
Do not autosquash unless they ask.

When they say squash, autosquash onto the parent of the oldest
commit that has a fixup:

`GIT_SEQUENCE_EDITOR=true git -C <checkout> -c commit.gpgsign=false rebase -i --autosquash --no-gpg-sign <parent>`

The tree after the rebase must match the tree from before it.
Do not push.
