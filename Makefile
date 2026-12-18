PROJECT = reverend
PROJECT_DESCRIPTION = Local review interface
PROJECT_VERSION = 0.1.0

# Dependencies.

DEPS = cowboy erlydtl
dep_cowboy_commit = 2.22.0

LOCAL_DEPS = crypto

PROJECT_ENV = [{port, 8080}]

# Templates compile to beams. debug_info lets Dialyzer read them,
# and -r ebin includes those beams because they have no .erl file.
DTL_OPTS = debug_info
DIALYZER_DIRS = -r ebin

REL_DEPS += relx

include erlang.mk
