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

-module(reverend_comments).
-behaviour(gen_server).

-include_lib("kernel/include/file.hrl").

-export([start_link/0]).
-export([append/5]).
-export([replace/2]).
-export([list/0]).
-export([path/0]).

-export([init/1]).
-export([handle_call/3]).
-export([handle_cast/2]).
-export([handle_info/2]).

start_link() ->
	gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

append(Name, Rev, Path, Line, Text)
		when is_binary(Name), is_binary(Rev), is_binary(Path),
			is_integer(Line), is_binary(Text), byte_size(Text) > 0 ->
	gen_server:call(?MODULE, {append, Name, Rev, Path, Line, Text}).

%% N is this note's place in list/0. The term stays, so later notes
%% keep their numbers. The atom deleted stands in for the text.
replace(N, Text) when is_integer(N), N >= 1, is_binary(Text),
		byte_size(Text) > 0; is_integer(N), N >= 1, Text =:= deleted ->
	Repos = case reverend_git:repos() of
		{ok, List} ->
			List;
		error ->
			[]
	end,
	gen_server:call(?MODULE, {replace, Repos, N, Text}).

replace_nth(_Repos, [], _N, _Text, _Acc) ->
	error;
replace_nth(Repos, [Term|Rest], N, Text, Acc) ->
	case note(Repos, Term) of
		false ->
			replace_nth(Repos, Rest, N, Text, [Term|Acc]);
		{true, _} when N =:= 1 ->
			{ok, lists:reverse(Acc, [set_text(Term, Text)|Rest])};
		{true, _} ->
			replace_nth(Repos, Rest, N - 1, Text, [Term|Acc])
	end.

set_text({Name, Rev, Path, Line, _Text}, Text)
		when is_binary(Name), is_binary(Rev), is_binary(Path),
			is_integer(Line) ->
	{Name, Rev, Path, Line, Text};
set_text({Rev, Path, Side, Line, _Text}, Text)
		when is_binary(Rev), is_binary(Path),
			(Side =:= old orelse Side =:= new), is_integer(Line) ->
	{Rev, Path, Side, Line, Text};
set_text({Rev, Path, Line, _Text}, Text)
		when is_binary(Rev), is_binary(Path), is_integer(Line) ->
	{Rev, Path, Line, Text}.

%% Append and replace run in this process so one cannot overwrite
%% the other. The replacement is written aside and renamed into place.
init([]) ->
	{ok, undefined}.

handle_call({append, Name, Rev, Path, Line, Text}, _From, State) ->
	{reply, do_append(Name, Rev, Path, Line, Text), State};
handle_call({replace, Repos, N, Text}, _From, State) ->
	{reply, do_replace(Repos, N, Text), State}.

handle_cast(_Request, State) ->
	{noreply, State}.

handle_info(_Info, State) ->
	{noreply, State}.

do_append(Name, Rev, Path, Line, Text) ->
	File = path(),
	ok = filelib:ensure_dir(File),
	%% ~p writes raw bytes. consult treats the file as UTF-8 unless
	%% the first line says otherwise, and then multi-byte paths break.
	Term = io_lib:format("~p.~n", [{Name, Rev, Path, Line, Text}]),
	%% open and change_mode follow a symlink. Refuse one. The read
	%% descriptor stays open across the append open so its inode
	%% cannot be reused by a file that open creates.
	case file:read_link_info(File) of
		{error, enoent} ->
			create_comments(File, [<<"%% coding: latin-1\n">>, Term]);
		%% An empty file has no coding header yet. A crash after
		%% create leaves one, and the next append must repair it.
		{ok, #file_info{type = regular, size = 0}} ->
			append_comments(File, [<<"%% coding: latin-1\n">>, Term]);
		{ok, #file_info{type = regular}} ->
			append_comments(File, Term);
		{ok, _} ->
			{error, eexist};
		{error, Reason} ->
			{error, Reason}
	end.

do_replace(Repos, N, Text) ->
	case read() of
		{ok, Terms} ->
			case replace_nth(Repos, Terms, N, Text, []) of
				{ok, New} ->
					write(New);
				error ->
					error
			end;
		{error, Reason} ->
			{error, Reason}
	end.

write(Terms) ->
	File = path(),
	ok = filelib:ensure_dir(File),
	Tmp = File ++ "." ++ integer_to_list(erlang:unique_integer([positive])),
	Body = [<<"%% coding: latin-1\n">> |
		[io_lib:format("~p.~n", [Term]) || Term <- Terms]],
	case create_comments(Tmp, Body) of
		ok ->
			case file:rename(Tmp, File) of
				ok ->
					ok;
				{error, Reason} ->
					_ = file:delete(Tmp),
					{error, Reason}
			end;
		{error, Reason} ->
			{error, Reason}
	end.

%% read does not create. A symlink that is already dangling fails
%% here, so append is not asked to create its target.
append_comments(File, Body) ->
	case file:open(File, [read]) of
		{ok, ReadFd} ->
			append_checked(File, ReadFd, Body);
		{error, Reason} ->
			{error, Reason}
	end.

append_checked(File, ReadFd, Body) ->
	case same_file(File, ReadFd) of
		ok ->
			case file:read_file_info(ReadFd) of
				{ok, #file_info{major_device = Dev, inode = Ino}} ->
					Result = append_inode(File, Dev, Ino, Body),
					_ = file:close(ReadFd),
					Result;
				{error, Reason} ->
					_ = file:close(ReadFd),
					{error, Reason}
			end;
		{error, Reason} ->
			_ = file:close(ReadFd),
			{error, Reason}
	end.

append_inode(File, Dev, Ino, Body) ->
	case file:open(File, [append, raw, binary]) of
		{ok, Fd} ->
			case file:read_file_info(Fd) of
				{ok, #file_info{type = regular, major_device = Dev,
						inode = Ino}} ->
					write_private(File, Fd, Body);
				{ok, _} ->
					_ = file:close(Fd),
					{error, eexist};
				{error, Reason} ->
					_ = file:close(Fd),
					{error, Reason}
			end;
		{error, Reason} ->
			{error, Reason}
	end.

%% exclusive fails when the name is already a symlink.
create_comments(File, Body) ->
	case file:open(File, [write, exclusive, raw, binary]) of
		{ok, Fd} ->
			case write_private(File, Fd, Body) of
				ok ->
					ok;
				%% eexist means this name is no longer the file we created.
				{error, eexist} = Error ->
					Error;
				{error, _} = Error ->
					_ = file:delete(File),
					Error
			end;
		{error, Reason} ->
			{error, Reason}
	end.

%% chmod is on the name, so it can hit a swapped symlink. The body
%% is written only when this descriptor is still mode 0600.
write_private(File, Fd, Body) ->
	case private_fd(File, Fd) of
		ok ->
			case file:write(Fd, Body) of
				ok ->
					file:close(Fd);
				{error, Reason} ->
					_ = file:close(Fd),
					{error, Reason}
			end;
		{error, Reason} ->
			_ = file:close(Fd),
			{error, Reason}
	end.

private_fd(File, Fd) ->
	case same_file(File, Fd) of
		ok ->
			case file:change_mode(File, 8#600) of
				ok ->
					case same_file(File, Fd) of
						ok ->
							private_mode(Fd);
						Error ->
							Error
					end;
				{error, Reason} ->
					{error, Reason}
			end;
		Error ->
			Error
	end.

private_mode(Fd) ->
	case file:read_file_info(Fd) of
		{ok, #file_info{mode = Mode}} when Mode band 8#077 =:= 0 ->
			ok;
		{ok, _} ->
			{error, eacces};
		{error, Reason} ->
			{error, Reason}
	end.

same_file(File, Fd) ->
	case {file:read_file_info(Fd), file:read_link_info(File)} of
		{{ok, #file_info{type = regular, major_device = Dev, inode = Ino}},
				{ok, #file_info{type = regular, major_device = Dev,
					inode = Ino}}} ->
			ok;
		{{ok, _}, {ok, _}} ->
			{error, eexist};
		{{error, Reason}, _} ->
			{error, Reason};
		{_, {error, Reason}} ->
			{error, Reason}
	end.

%% Comments in the order they were written. The name is the checkout
%% the line was read from. An older record without a name is kept
%% when exactly one checkout is configured. {Revision, Path, Side,
%% Line, Text} is that older shape. One revision on the old side
%% names the child; the line is in the parent. A range Base..Head
%% is the old branch page: the old line is in Base and the new
%% line is in Head. The text is the atom deleted when the note
%% was removed.
list() ->
	Repos = case reverend_git:repos() of
		{ok, List} ->
			List;
		error ->
			[]
	end,
	{ok, Terms} = read(),
	lists:filtermap(fun(Term) -> note(Repos, Term) end, Terms).

note(Repos, {Name, Rev, Path, Line, Text})
		when is_binary(Name), is_binary(Rev), is_binary(Path),
			is_integer(Line),
			(is_binary(Text) orelse Text =:= deleted) ->
	case lists:keymember(Name, 1, Repos) of
		true ->
			{true, {Name, Rev, Path, Line, Text}};
		false ->
			false
	end;
note([{Name, _Repo}], {Rev, Path, Line, Text})
		when is_binary(Rev), is_binary(Path), is_integer(Line),
			(is_binary(Text) orelse Text =:= deleted) ->
	{true, {Name, Rev, Path, Line, Text}};
note([{Name, _Repo}], {Rev, Path, new, Line, Text})
		when is_binary(Rev), is_binary(Path), is_integer(Line),
			(is_binary(Text) orelse Text =:= deleted) ->
	{true, {Name, new_rev(Rev), Path, Line, Text}};
note([{Name, Repo}], {Rev, Path, old, Line, Text})
		when is_binary(Rev), is_binary(Path), is_integer(Line),
			(is_binary(Text) orelse Text =:= deleted) ->
	{true, {Name, old_rev(Repo, Rev), Path, Line, Text}};
note(_, _) ->
	false.

new_rev(Rev) ->
	case binary:split(Rev, <<"..">>) of
		[_Old, New] ->
			New;
		[Sha] ->
			Sha
	end.

old_rev(Repo, Rev) ->
	case binary:split(Rev, <<"..">>) of
		[Old, _New] ->
			Old;
		[Sha] ->
			reverend_git:old_rev(Repo, Sha)
	end.

read() ->
	File = path(),
	case file:read_link_info(File) of
		{ok, #file_info{type = regular}} ->
			read_terms(File);
		{ok, _} ->
			{error, eexist};
		{error, enoent} ->
			{ok, []};
		{error, Reason} ->
			{error, Reason}
	end.

%% file:consult opens the name again. Read this descriptor, which
%% already matched, so a swapped symlink is not decoded.
read_terms(File) ->
	case file:open(File, [read]) of
		{ok, Fd} ->
			case same_file(File, Fd) of
				ok ->
					Terms = consult_fd(Fd),
					_ = file:close(Fd),
					Terms;
				{error, Reason} ->
					_ = file:close(Fd),
					{error, Reason}
			end;
		{error, Reason} ->
			{error, Reason}
	end.

consult_fd(Fd) ->
	_ = epp:set_encoding(Fd),
	consult_fd(Fd, 1, []).

consult_fd(Fd, Line, Acc) ->
	case io:read(Fd, '', Line) of
		{ok, Term, EndLine} ->
			consult_fd(Fd, EndLine, [Term|Acc]);
		{error, Error} ->
			{error, Error};
		{error, Error, _Line} ->
			{error, Error};
		{eof, _Line} ->
			{ok, lists:reverse(Acc)}
	end.

path() ->
	case application:get_env(reverend, comments_file) of
		{ok, Path} when is_list(Path) ->
			Path;
		{ok, Path} when is_binary(Path) ->
			binary_to_list(Path);
		undefined ->
			"comments"
	end.
