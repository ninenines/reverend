%% Copyright (c) Loïc Hoguin <essen@ninenines.eu>
%%
%% Permission to use, copy, modify, and/or distribute this software for any
%% purpose with or without fee is hereby granted, provided that the above
%% copyright notice and this permission notice appear in all copies.
%%
%% THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
%% WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
%% MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
%% ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
%% WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
%% ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
%% OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

-module(reverend_git).

-export([repos/0]).
-export([repo/1]).
-export([base/1]).
-export([log/2]).
-export([overview/2]).
-export([resolve/2]).
-export([parent/2]).
-export([head/1]).
-export([old_rev/2]).
-export([subject/2]).
-export([committed/2]).
-export([diff/3]).
-export([ancestry/3]).
-export([common/3]).
-export([touches/4]).
-export([last_touch/3]).
-export([changes/3]).
-export([diff_blobs/5]).
-export([blob/3]).
-export([highlight_lines/2]).

-define(EMPTY_TREE, "4b825dc642cb6eb9a060e54bf8d69288fbee4904").
-define(MAX_BYTES, 16777216).

%% Names are URL slugs. Paths are checkout roots. Config order is kept.
repos() ->
	case application:get_env(reverend, repos) of
		{ok, List} when is_list(List), List =/= [] ->
			entries(List, []);
		_ ->
			error
	end.

repo(Name) when is_binary(Name) ->
	case repos() of
		{ok, Repos} ->
			case lists:keyfind(Name, 1, Repos) of
				{_, Path} ->
					{ok, Path};
				false ->
					error
			end;
		error ->
			error
	end;
repo(_) ->
	error.

entries([], Acc) ->
	{ok, lists:reverse(Acc)};
entries([{Name0, Path0}|Rest], Acc) ->
	case {entry_name(Name0), entry_path(Path0)} of
		{{ok, Name}, {ok, Path}} ->
			case lists:keymember(Name, 1, Acc) of
				true ->
					error({duplicate_repo, Name});
				false ->
					entries(Rest, [{Name, Path}|Acc])
			end;
		_ ->
			error
	end;
entries(_, _) ->
	error.

entry_name(Name) when is_atom(Name), Name =/= '' ->
	entry_name(atom_to_binary(Name, utf8));
entry_name(Name) when is_binary(Name) ->
	case slug(Name) of
		true ->
			{ok, Name};
		false ->
			error
	end;
entry_name(_) ->
	error.

entry_path(Path) when is_list(Path), Path =/= "" ->
	{ok, Path};
entry_path(Path) when is_binary(Path), Path =/= <<>> ->
	{ok, Path};
entry_path(_) ->
	error.

slug(Name) ->
	slug(Name, true).

slug(<<>>, Empty) ->
	not Empty;
slug(<<C, Rest/binary>>, _)
		when C >= $a, C =< $z; C >= $A, C =< $Z; C >= $0, C =< $9;
			C =:= $_; C =:= $.; C =:= $- ->
	slug(Rest, false);
slug(_, _) ->
	false.

%% Commits after the merge-base with upstream, or master, or main.
%% The branch is refs/heads/master, never a tag of the same name.
base(Repo) ->
	case upstream(Repo) of
		{ok, Ref} ->
			merge_base(Repo, Ref);
		error ->
			fallback_base(Repo, [<<"refs/heads/master">>, <<"refs/heads/main">>])
	end.

log(Repo, Base) when is_binary(Base) ->
	case git(Repo, ["log", "--reverse", "--format=%H%x00%s",
			<<Base/binary, "..HEAD">>]) of
		{ok, Out} ->
			{ok, parse_log(Out)};
		error ->
			error
	end.

%% Branch name, per-commit shortstats, and the shortstat of Base..HEAD.
overview(Repo, Base) when is_binary(Base) ->
	case {branch_name(Repo), log_stats(Repo, Base), range_stat(Repo, Base)} of
		{{ok, Branch}, {ok, Commits}, {ok, {Files, Added, Removed}}} ->
			{ok, #{
				name => repo_name(Repo),
				branch => Branch,
				commits => Commits,
				files => Files,
				added => Added,
				removed => Removed
			}};
		_ ->
			error
	end.

resolve(Repo, Sha) when is_binary(Sha) ->
	case is_hex(Sha) of
		true ->
			rev_parse(Repo, string:lowercase(Sha));
		false ->
			error
	end.

parent(Repo, Sha) when is_binary(Sha) ->
	case git(Repo, ["rev-parse", "--verify", "--quiet", <<Sha/binary, "^">>]) of
		{ok, Out} ->
			{ok, trim(Out)};
		error ->
			root
	end.

head(Repo) ->
	rev_parse(Repo, "HEAD").

old_rev(Repo, Sha) ->
	case parent(Repo, Sha) of
		{ok, Parent} ->
			Parent;
		root ->
			list_to_binary(?EMPTY_TREE)
	end.

subject(Repo, Sha) ->
	case git(Repo, ["log", "-1", "--format=%s", Sha]) of
		{ok, Out} ->
			{ok, trim(Out)};
		error ->
			error
	end.

%% The date git log shows. The empty tree is not a commit: git log
%% exits 0 and prints nothing.
committed(_Repo, <<?EMPTY_TREE>>) ->
	error;
committed(Repo, Sha) when is_binary(Sha) ->
	case git(Repo, ["log", "-1", "--format=%ai", Sha]) of
		{ok, Out} ->
			case trim(Out) of
				<<>> ->
					error;
				Date ->
					{ok, Date}
			end;
		error ->
			error
	end.

diff(Repo, Old, New) ->
	git(Repo, [
		"-c", "diff.suppressBlankEmpty=false",
		"-c", "diff.noprefix=false",
		"diff", "--no-color", "--no-ext-diff", "--no-textconv",
		"--src-prefix=a/", "--dst-prefix=b/",
		"-U3", Old, New
	]).

%% Commits after From up to To, each with its parents.
%% Empty when From is not an ancestor of To. The list order is not a path:
%% two commits in a row are not always parent and child.
ancestry(_Repo, From, To)
		when From =:= <<?EMPTY_TREE>>; To =:= <<?EMPTY_TREE>> ->
	{ok, []};
ancestry(Repo, From, To) when is_binary(From), is_binary(To) ->
	case git(Repo, ["rev-list", "--ancestry-path", "--parents",
			<<From/binary, "..", To/binary>>]) of
		{ok, Out} ->
			{ok, [parent_line(Line) || Line <- lines(Out), Line =/= <<>>]};
		error ->
			error
	end.

parent_line(Line) ->
	[Commit|Parents] = binary:split(Line, <<" ">>, [global]),
	{Commit, Parents}.

%% Best common ancestor, or none when the histories do not meet.
%% The empty tree is not a commit.
common(_Repo, A, B) when A =:= <<?EMPTY_TREE>>; B =:= <<?EMPTY_TREE>> ->
	{ok, none};
common(Repo, A, B) when is_binary(A), is_binary(B) ->
	case git(Repo, ["merge-base", A, B]) of
		{ok, Out} ->
			case trim(Out) of
				<<>> ->
					{ok, none};
				Sha ->
					{ok, Sha}
			end;
		error ->
			{ok, none}
	end.

%% Newest commit up to Rev that touches Path, or none.
%% *, ?, [] and a leading colon are pathspec magic, so the path is literal.
last_touch(Repo, Rev, Path) when is_binary(Rev), is_binary(Path) ->
	case git(Repo, ["rev-list", "-1", Rev, "--", literal(Path)]) of
		{ok, Out} ->
			case trim(Out) of
				<<>> ->
					{ok, none};
				Sha ->
					{ok, Sha}
			end;
		error ->
			error
	end.

%% Commits in From..To that touch Path.
touches(Repo, From, To, Path)
		when is_binary(From), is_binary(To), is_binary(Path) ->
	case git(Repo, ["rev-list", "--ancestry-path",
			<<From/binary, "..", To/binary>>, "--", literal(Path)]) of
		{ok, Out} ->
			{ok, [Sha || Sha <- lines(Out), Sha =/= <<>>]};
		error ->
			error
	end.

%% modified | deleted | {rename, NewPath} for each path in From.
%% A path-limited diff hides a rename, so this is name-status.
changes(Repo, From, To) when is_binary(From), is_binary(To) ->
	case git(Repo, ["diff", "--find-renames", "--name-status", "-z",
			From, To]) of
		{ok, Out} ->
			{ok, name_status(binary:split(Out, <<0>>, [global]), #{})};
		error ->
			error
	end.

%% Content hunks between two blobs. Paths may differ after a rename.
diff_blobs(Repo, From, FromPath, To, ToPath) ->
	git(Repo, [
		"-c", "diff.suppressBlankEmpty=false",
		"-c", "diff.noprefix=false",
		"diff", "--no-color", "--no-ext-diff", "--no-textconv",
		"--no-renames", "-U0",
		spec(From, FromPath), spec(To, ToPath)
	]).

blob(_Repo, _Rev, undefined) ->
	{ok, <<>>};
blob(Repo, Rev, Path) ->
	git(Repo, ["show", "--no-textconv", spec(Rev, Path)]).

%% Highlight the whole file, then split lines. Tags are closed per
%% line, but a token that spans lines is only correct when the
%% highlighter sees the whole file.
highlight_lines(_Lang, <<>>) ->
	[];
highlight_lines(Lang, Content) ->
	Plain = source_lines(Content),
	case Lang of
		undefined ->
			[escape(Line) || Line <- Plain];
		_ ->
			case highlight(Lang, Content) of
				{ok, Html} ->
					Lines = html_lines(Html),
					case length(Lines) =:= length(Plain) of
						true ->
							Lines;
						false ->
							[escape(Line) || Line <- Plain]
					end;
				error ->
					[escape(Line) || Line <- Plain]
			end
	end.

%% Internal.

fallback_base(_Repo, []) ->
	error;
fallback_base(Repo, [Ref|Refs]) ->
	case git(Repo, ["show-ref", "--verify", "--quiet", Ref]) of
		{ok, _} ->
			merge_base(Repo, Ref);
		error ->
			fallback_base(Repo, Refs)
	end.

upstream(Repo) ->
	case git(Repo, ["rev-parse", "--abbrev-ref", "HEAD"]) of
		{ok, Out} ->
			case trim(Out) of
				<<"HEAD">> ->
					error;
				Name ->
					branch_upstream(Repo, Name)
			end;
		error ->
			error
	end.

branch_upstream(Repo, Name) ->
	case {config(Repo, <<"branch.", Name/binary, ".remote">>),
			config(Repo, <<"branch.", Name/binary, ".merge">>)} of
		{{ok, Remote}, {ok, Merge}} ->
			{ok, tracking_ref(Remote, Merge)};
		_ ->
			error
	end.

config(Repo, Key) ->
	case git(Repo, ["config", "--get", Key]) of
		{ok, Out} ->
			{ok, trim(Out)};
		error ->
			error
	end.

%% "." is a local upstream. Anything else is a remote-tracking ref.
tracking_ref(<<$.>>, Merge) ->
	Merge;
tracking_ref(Remote, <<"refs/heads/", Branch/binary>>) ->
	<<"refs/remotes/", Remote/binary, "/", Branch/binary>>;
tracking_ref(Remote, Merge) ->
	<<Remote/binary, "/", Merge/binary>>.

merge_base(Repo, Ref) ->
	case git(Repo, ["merge-base", "HEAD", Ref]) of
		{ok, Out} ->
			{ok, trim(Out)};
		error ->
			error
	end.

rev_parse(Repo, Rev) ->
	case git(Repo, ["rev-parse", "--verify", "--quiet", rev_arg(Rev)]) of
		{ok, Out} ->
			{ok, trim(Out)};
		error ->
			error
	end.

rev_arg(Rev) when is_binary(Rev) ->
	<<Rev/binary, "^{commit}">>;
rev_arg(Rev) when is_list(Rev) ->
	Rev ++ "^{commit}".

parse_log(Bin) ->
	[parse_log_line(Line) || Line <- lines(Bin), Line =/= <<>>].

parse_log_line(Line) ->
	[Sha, Subject] = binary:split(Line, <<0>>),
	#{sha => Sha, subject => Subject}.

branch_name(Repo) ->
	case git(Repo, ["rev-parse", "--abbrev-ref", "HEAD"]) of
		{ok, Out} ->
			{ok, trim(Out)};
		error ->
			error
	end.

repo_name(Repo) when is_list(Repo) ->
	list_to_binary(filename:basename(Repo));
repo_name(Repo) when is_binary(Repo) ->
	repo_name(binary_to_list(Repo)).

log_stats(Repo, Base) ->
	case git(Repo, ["log", "--reverse", "--format=%H%x00%s", "--shortstat",
			<<Base/binary, "..HEAD">>]) of
		{ok, Out} ->
			{ok, parse_stats(Out)};
		error ->
			error
	end.

range_stat(Repo, Base) ->
	case git(Repo, ["diff", "--shortstat", Base, "HEAD"]) of
		{ok, Out} ->
			{ok, parse_shortstat(trim(Out))};
		error ->
			error
	end.

%% A commit line is sha, NUL, subject. The shortstat, when git prints
%% one, is the next non-empty line. An empty commit has no shortstat.
parse_stats(Bin) ->
	lists:reverse(parse_stats(lines(Bin), undefined, [])).

parse_stats([<<>>|Rest], Commit, Acc) ->
	parse_stats(Rest, Commit, Acc);
parse_stats([Line|Rest], undefined, Acc) ->
	parse_stats(Rest, stat_header(Line), Acc);
parse_stats([Line|Rest], Commit, Acc) ->
	case binary:match(Line, <<0>>) of
		nomatch ->
			parse_stats(Rest, undefined, [stat_line(Commit, Line)|Acc]);
		_ ->
			parse_stats(Rest, stat_header(Line), [stat_line(Commit, <<>>)|Acc])
	end;
parse_stats([], undefined, Acc) ->
	Acc;
parse_stats([], Commit, Acc) ->
	[stat_line(Commit, <<>>)|Acc].

stat_header(Line) ->
	[Sha, Subject] = binary:split(Line, <<0>>),
	#{sha => Sha, subject => Subject}.

stat_line(Commit, Line) ->
	{Files, Added, Removed} = parse_shortstat(trim(Line)),
	Commit#{files => Files, added => Added, removed => Removed}.

parse_shortstat(<<>>) ->
	{0, 0, 0};
parse_shortstat(Bin) ->
	case numbers(Bin) of
		[Files] ->
			{Files, 0, 0};
		[Files, N] ->
			case binary:match(Bin, <<"deletion">>) of
				nomatch ->
					{Files, N, 0};
				_ ->
					{Files, 0, N}
			end;
		[Files, Added, Removed] ->
			{Files, Added, Removed}
	end.

numbers(Bin) ->
	numbers(Bin, []).

numbers(<<>>, Acc) ->
	lists:reverse(Acc);
numbers(<<C, Rest/binary>>, Acc) when C >= $0, C =< $9 ->
	{N, Rest1} = number(Rest, C - $0),
	numbers(Rest1, [N|Acc]);
numbers(<<_, Rest/binary>>, Acc) ->
	numbers(Rest, Acc).

number(<<C, Rest/binary>>, N) when C >= $0, C =< $9 ->
	number(Rest, N * 10 + C - $0);
number(Rest, N) ->
	{N, Rest}.

spec(Rev, Path) ->
	<<Rev/binary, ":", Path/binary>>.

literal(Path) ->
	<<":(literal)", Path/binary>>.

name_status([<<>>], Acc) ->
	Acc;
name_status([], Acc) ->
	Acc;
name_status([<<"R", _/binary>>, Old, New|Rest], Acc) ->
	name_status(Rest, Acc#{Old => {rename, New}});
name_status([<<"C", _/binary>>, _Old, _New|Rest], Acc) ->
	name_status(Rest, Acc);
name_status([<<"D">>, Path|Rest], Acc) ->
	name_status(Rest, Acc#{Path => deleted});
name_status([<<"A">>, _Path|Rest], Acc) ->
	name_status(Rest, Acc);
name_status([_Status, Path|Rest], Acc) ->
	name_status(Rest, Acc#{Path => modified}).

git(Repo, Args) ->
	case {os:find_executable("env"), os:find_executable("git")} of
		{false, _} ->
			error;
		{_, false} ->
			error;
		{Env, Git} ->
			%% GIT_DIR and its siblings override -C.
			exec(Env, [
				"-u", "GIT_DIR",
				"-u", "GIT_WORK_TREE",
				"-u", "GIT_OBJECT_DIRECTORY",
				"-u", "GIT_NAMESPACE",
				Git, "-c", "color.ui=false", "-C", Repo | Args
			], [])
	end.

highlight(_Lang, Content) when byte_size(Content) > ?MAX_BYTES ->
	error;
highlight(Lang, Content) ->
	Dir = filename:basedir(user_cache, "reverend"),
	ok = filelib:ensure_dir(filename:join(Dir, "x")),
	ok = file:change_mode(Dir, 8#700),
	Name = filename:join(Dir, integer_to_list(erlang:unique_integer([positive]))),
	case file:write_file(Name, Content, [exclusive]) of
		ok ->
			ok = file:change_mode(Name, 8#600),
			try
				exec(os:find_executable("source-highlight"),
					highlight_args(Lang, Name), [])
			after
				file:delete(Name)
			end;
		{error, eexist} ->
			error
	end.

%% source-highlight ships no AsciiDoc language.
highlight_args(<<"asciidoc">>, Name) ->
	["--lang-def", filename:join(code:priv_dir(reverend), "asciidoc.lang"),
		"-s", "asciidoc",
		"-f", "html", "--no-doc",
		"-i", Name, "-o", "STDOUT"];
highlight_args(Lang, Name) ->
	["-s", binary_to_list(Lang),
		"-f", "html", "--no-doc",
		"-i", Name, "-o", "STDOUT"].

exec(false, _Args, _PortOpts) ->
	error;
exec(Exe, Args, PortOpts) ->
	Port = open_port({spawn_executable, Exe}, [
		{args, Args},
		binary,
		exit_status,
		use_stdio
		| PortOpts
	]),
	collect(Port, [], 0).

collect(Port, Acc, Size) ->
	receive
		{Port, {data, Data}} when Size + byte_size(Data) > ?MAX_BYTES ->
			port_close(Port),
			flush_port(Port),
			error;
		{Port, {data, Data}} ->
			collect(Port, [Data|Acc], Size + byte_size(Data));
		{Port, {exit_status, 0}} ->
			{ok, iolist_to_binary(lists:reverse(Acc))};
		{Port, {exit_status, _}} ->
			error
	after 60000 ->
		port_close(Port),
		flush_port(Port),
		error
	end.

flush_port(Port) ->
	receive
		{Port, _} ->
			flush_port(Port)
	after 0 ->
		ok
	end.

trim(Bin) ->
	string:trim(Bin, both, "\r\n").

is_hex(Sha) ->
	Size = byte_size(Sha),
	Size >= 4 andalso Size =< 40 andalso all_hex(Sha).

all_hex(<<>>) ->
	true;
all_hex(<<C, Rest/binary>>)
		when C >= $0, C =< $9; C >= $a, C =< $f; C >= $A, C =< $F ->
	all_hex(Rest);
all_hex(_) ->
	false.

lines(Bin) ->
	binary:split(Bin, <<"\n">>, [global]).

source_lines(Bin) ->
	drop_trailing_empty(binary:split(Bin, <<"\n">>, [global])).

html_lines(Html) ->
	Body0 = case binary:split(Html, <<"<pre><tt>">>) of
		[_, Rest] ->
			Rest;
		[Only] ->
			Only
	end,
	Body = case binary:split(Body0, <<"</tt></pre>">>) of
		[Inner, _] ->
			Inner;
		_ ->
			Body0
	end,
	drop_trailing_empty(binary:split(Body, <<"\n">>, [global])).

drop_trailing_empty(Parts) ->
	case lists:reverse(Parts) of
		[<<>>|Rev] ->
			lists:reverse(Rev);
		_ ->
			Parts
	end.

escape(Bin) ->
	Bin1 = binary:replace(Bin, <<"&">>, <<"&amp;">>, [global]),
	Bin2 = binary:replace(Bin1, <<"<">>, <<"&lt;">>, [global]),
	Bin3 = binary:replace(Bin2, <<">">>, <<"&gt;">>, [global]),
	binary:replace(Bin3, <<"\"">>, <<"&quot;">>, [global]).
