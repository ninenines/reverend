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

-module(reverend_diff).

-export([render/5]).

render(Repo, OldRev, NewRev, Diff, Meta) ->
	Files = parse(Diff),
	Name = maps:get(name, Meta),
	{Notes, _} = project(Repo, Name, OldRev, NewRev, maps:get(notes, Meta), #{}),
	iolist_to_binary([render_file(Repo, OldRev, NewRev, File, Meta, Notes)
		|| File <- Files]).

%% The diff selects rows. Removed lines come from the old blob and
%% the other lines come from the new blob, both highlighted whole.

render_file(_Repo, _OldRev, _NewRev, File=#{binary := true}, _Meta, _Notes) ->
	[heading(File), <<"<p>Binary file.</p>\n">>];
render_file(Repo, OldRev, NewRev, File, Meta, Notes) ->
	#{old_path := OldPath, new_path := NewPath, rows := Rows} = File,
	OldLines = list_to_tuple(lines(Repo, OldRev, OldPath)),
	NewLines = list_to_tuple(lines(Repo, NewRev, NewPath)),
	[
		heading(File),
		<<"<table class=\"diff\">\n">>,
		[render_row(Row, OldLines, NewLines, OldRev, NewRev, File, Meta, Notes)
			|| Row <- Rows],
		<<"</table>\n">>
	].

heading(#{path := Path, old_path := Old, new_path := New})
		when Old =/= undefined, New =/= undefined, Old =/= New ->
	[<<"<h2>">>, escape(Path), <<"</h2>\n<p>Renamed from ">>,
		escape(Old), <<".</p>\n">>];
heading(#{path := Path}) ->
	[<<"<h2>">>, escape(Path), <<"</h2>\n">>].

lines(_Repo, _Rev, undefined) ->
	[];
lines(Repo, Rev, Path) ->
	case reverend_git:blob(Repo, Rev, Path) of
		{ok, <<>>} ->
			[];
		{ok, Bin} ->
			case binary:match(Bin, <<0>>) of
				nomatch ->
					reverend_git:highlight_lines(lang(Path), Bin);
				_ ->
					[]
			end;
		error ->
			[]
	end.

render_row(gap, _OldLines, _NewLines, _OldRev, _NewRev, _File, _Meta, _Notes) ->
	<<"<tr class=\"gap\"><td colspan=\"4\"></td></tr>\n">>;
render_row(#{kind := Kind, text := Text} = Row, OldLines, NewLines,
		OldRev, NewRev, File, Meta, Notes) ->
	{Sign, Side, Line, Lines, Rev} = case Kind of
		del ->
			{<<"-">>, <<"old">>, maps:get(old, Row), OldLines, OldRev};
		add ->
			{<<"+">>, <<"new">>, maps:get(new, Row), NewLines, NewRev};
		ctx ->
			{<<>>, <<"new">>, maps:get(new, Row), NewLines, NewRev}
	end,
	Html = line_html(Lines, Line, Text),
	Path = row_path(Kind, File),
	#{name := Name, return := Return, token := Token} = Meta,
	LineNotes = maps:get({Rev, Path, Line}, Notes, []),
	[
		<<"<tr class=\"">>, class(Kind), <<" line\">">>,
		<<"<td class=\"gutter\">">>, Sign, <<"</td>">>,
		<<"<td class=\"num\">">>, num(maps:get(old, Row)), <<"</td>">>,
		<<"<td class=\"num\">">>, num(maps:get(new, Row)), <<"</td>">>,
		<<"<td class=\"code\">">>, Html, <<"</td>">>,
		<<"</tr>\n">>,
		<<"<tr class=\"">>, class(Kind), <<"\">">>,
		<<"<td colspan=\"4\">">>,
		notes_html(Name, LineNotes, Return, Token),
		comment_form(Name, Rev, Path, Side, Line, Return, Token,
			LineNotes =/= []),
		<<"</td></tr>\n">>
	].

project(Repo, Name, OldRev, NewRev, Notes, Cache) ->
	{Map, Cache1} = lists:foldl(fun({N, Note}, Acc) ->
		place(Repo, Name, OldRev, NewRev, N, Note, Acc)
	end, {#{}, Cache}, numbered(Notes)),
	{maps:map(fun(_Key, Items) -> lists:reverse(Items) end, Map), Cache1}.

%% #comment-N is the comment's place in the file. Appending does
%% not renumber the earlier comments.
numbered(Notes) ->
	numbered(Notes, 1).

numbered([], _) ->
	[];
numbered([Note|Notes], N) ->
	[{N, Note}|numbered(Notes, N + 1)].

place(Repo, Name, OldRev, NewRev, N,
		{Name, NoteRev, Path, Line, Text}, {Map, Cache}) ->
	{Keys, Cache1} = mapped(Repo, NoteRev, OldRev, NewRev, Path, Line, Cache),
	case Keys of
		[] ->
			{Map, Cache1};
		_ ->
			{When, Cache2} = committed_at(Repo, NoteRev, Cache1),
			Note = {N, When, NoteRev, Text},
			{lists:foldl(fun(Key, Acc) ->
				maps:update_with(Key, fun(Notes) -> [Note|Notes] end,
					[Note], Acc)
			end, Map, Keys), Cache2}
	end;
place(_Repo, _Name, _OldRev, _NewRev, _N, _Note, Acc) ->
	Acc.

committed_at(Repo, Rev, Cache) ->
	Key = {committed, Rev},
	case maps:find(Key, Cache) of
		{ok, When} ->
			{When, Cache};
		error ->
			When = format_committed(Repo, Rev),
			{When, Cache#{Key => When}}
	end.

format_committed(Repo, Rev) ->
	case reverend_git:committed(Repo, Rev) of
		{ok, Date} ->
			format_when(Date);
		error ->
			error
	end.

format_when(<<Y:4/binary, "-", Month:2/binary, "-", Day:2/binary, " ",
		H:2/binary, ":", Min:2/binary, ":", _/binary>>) ->
	<<(day(Day))/binary, " ", (month(Month))/binary, " ", Y/binary,
		", ", H/binary, ":", Min/binary>>;
format_when(Date) when is_binary(Date) ->
	Date.

day(<<$0, C>>) ->
	<<C>>;
day(Day) ->
	Day.

month(Month) ->
	element(binary_to_integer(Month), {
		<<"Jan">>, <<"Feb">>, <<"Mar">>, <<"Apr">>,
		<<"May">>, <<"Jun">>, <<"Jul">>, <<"Aug">>,
		<<"Sep">>, <<"Oct">>, <<"Nov">>, <<"Dec">>
	}).

%% The removed row and the added row are the same line. The comment
%% goes on the added row. A line that remains only on the old side
%% keeps the comment there.
mapped(Repo, NoteRev, OldRev, NewRev, Path, Line, Cache) ->
	{Old, Cache1} = map_key(Repo, NoteRev, OldRev, Path, Line, Cache),
	{New, Cache2} = map_key(Repo, NoteRev, NewRev, Path, Line, Cache1),
	{case New of
		error ->
			case Old of
				error ->
					[];
				_ ->
					[Old]
			end;
		_ ->
			[New]
	end, Cache2}.

map_key(Repo, NoteRev, Rev, Path, Line, Cache) ->
	case map_line(Repo, NoteRev, Rev, Path, Line, Cache) of
		{{ok, MappedPath, Mapped}, Cache1} ->
			{{Rev, MappedPath, Mapped}, Cache1};
		{error, Cache1} ->
			{error, Cache1}
	end.

%% Walk one parent edge at a time. A diff of the two ends folds an
%% insertion into an edit of the next line, so the comment would sit
%% on the inserted line instead of the one it was written on.
%% Diverged commits meet at the merge-base. One diff of the tips
%% does the same fold.
map_line(_Repo, Rev, Rev, Path, Line, Cache) ->
	{{ok, Path, Line}, Cache};
map_line(Repo, From, To, Path, Line, Cache) ->
	case direction(Repo, From, To, Cache) of
		{forward, Cache1} ->
			walk(forward, Repo, From, To, From, To, Path, Line, Cache1);
		{backward, Cache1} ->
			walk(backward, Repo, From, To, To, From, Path, Line, Cache1);
		{via, Base, Cache1} ->
			case map_line(Repo, From, Base, Path, Line, Cache1) of
				{{ok, Path1, Line1}, Cache2} ->
					map_line(Repo, Base, To, Path1, Line1, Cache2);
				Other ->
					Other
			end;
		{direct, Cache1} ->
			step(Repo, From, To, Path, Line, Cache1)
	end.

direction(Repo, From, To, Cache) ->
	case ancestry(Repo, From, To, Cache) of
		{{ok, _}, Cache1} ->
			{forward, Cache1};
		{_, Cache1} ->
			case ancestry(Repo, To, From, Cache1) of
				{{ok, _}, Cache2} ->
					{backward, Cache2};
				{_, Cache2} ->
					diverge(Repo, From, To, Cache2)
			end
	end.

diverge(Repo, From, To, Cache) ->
	case common(Repo, From, To, Cache) of
		{none, Cache1} ->
			{direct, Cache1};
		{Base, Cache1} when Base =:= From; Base =:= To ->
			{direct, Cache1};
		{Base, Cache1} ->
			{via, Base, Cache1}
	end.

common(Repo, A, B, Cache) ->
	Key = case A < B of
		true ->
			{base, A, B};
		false ->
			{base, B, A}
	end,
	case maps:find(Key, Cache) of
		{ok, Value} ->
			{Value, Cache};
		error ->
			{ok, Value} = reverend_git:common(Repo, A, B),
			{Value, Cache#{Key => Value}}
	end.

walk(_Dir, _Repo, To, To, _Older, _Newer, Path, Line, Cache) ->
	{{ok, Path, Line}, Cache};
walk(Dir, Repo, From, To, Older, Newer, Path, Line, Cache) ->
	case next_rev(Dir, Repo, From, To, Older, Newer, Path, Line, Cache) of
		{error, Cache1} ->
			{error, Cache1};
		{Next, Cache1} ->
			case step(Repo, From, Next, Path, Line, Cache1) of
				{error, Cache2} ->
					{error, Cache2};
				{{ok, Path1, Line1}, Cache2} ->
					walk(Dir, Repo, Next, To, Older, Newer, Path1, Line1, Cache2)
			end
	end.

next_rev(Dir, Repo, From, To, Older, Newer, Path, Line, Cache) ->
	{{ok, Graph}, Cache1} = ancestry(Repo, Older, Newer, Cache),
	case candidates(Dir, From, To, Graph) of
		[] ->
			{error, Cache1};
		[Next] ->
			{Next, Cache1};
		Many ->
			pick(Dir, Repo, From, To, Older, Newer, Path, Line,
				Many, Graph, Cache1)
	end.

candidates(forward, From, To, #{children := Children}) ->
	[C || C <- maps:get(From, Children, []), reachable(C, To, Children)];
candidates(backward, From, To, #{parents := Parents}) ->
	[P || P <- maps:get(From, Parents, []), reachable(P, To, Parents)].

pick(Dir, Repo, From, To, Older, Newer, Path, Line,
		Candidates, Graph, Cache) ->
	case touches(Repo, Older, Newer, Path, Cache) of
		{error, Cache1} ->
			{error, Cache1};
		{Touched, Cache1} ->
			case last_touch(Repo, Newer, Path, Cache1) of
				{error, Cache2} ->
					{error, Cache2};
				{Last, Cache2} ->
					choose(Repo, Dir, From, To, Candidates, Touched,
						Graph, Last, Path, Line, Cache2)
			end
	end.

%% The commit that last touched the file is where the line lives.
%% When both sides touched it, take the side that changed this line.
%% Counting every edit of the file follows the noisier parent, and
%% the next step folds the insert into the line.
choose(Repo, Dir, From, To, Candidates, Touched, Graph, Last,
		Path, Line, Cache) ->
	#{children := Children} = Graph,
	case [C || C <- Candidates, reaches_file(C, Last, Children)] of
		[] ->
			choose_score(Repo, Dir, From, To, Candidates, Touched,
				Graph, Path, Line, Cache);
		[One] ->
			{One, Cache};
		Many ->
			choose_score(Repo, Dir, From, To, Many, Touched,
				Graph, Path, Line, Cache)
	end.

reaches_file(_Cand, none, _Children) ->
	false;
reaches_file(Cand, Last, Children) ->
	reachable(Cand, Last, Children).

choose_score(Repo, Dir, From, To, [Cand|Rest], Touched, Graph,
		Path, Line, Cache) ->
	{Score, Cache1} = score_edge(Repo, Dir, From, Cand, To, Path, Line,
		Touched, Graph, Cache),
	choose_score(Repo, Dir, From, To, Rest, Touched, Graph, Path, Line,
		Cache1, Cand, Score).

choose_score(_Repo, _Dir, _From, _To, [], _Touched, _Graph, _Path, _Line,
		Cache, Best, _Score) ->
	{Best, Cache};
choose_score(Repo, Dir, From, To, [Cand|Rest], Touched, Graph, Path, Line,
		Cache, Best, Score) ->
	{Score1, Cache1} = score_edge(Repo, Dir, From, Cand, To, Path, Line,
		Touched, Graph, Cache),
	case Score1 > Score of
		true ->
			choose_score(Repo, Dir, From, To, Rest, Touched, Graph,
				Path, Line, Cache1, Cand, Score1);
		false ->
			choose_score(Repo, Dir, From, To, Rest, Touched, Graph,
				Path, Line, Cache1, Best, Score)
	end.

%% More commits that changed this line, then fewer commits jumped over.
score_edge(Repo, Dir, From, Cand, To, Path, Line, Touched, Graph, Cache) ->
	#{children := Children} = Graph,
	{N, Cache1} = line_changes(Repo, Dir, From, Cand, To, Path, Line,
		Graph, Cache),
	{{N, -skipped(From, Cand, Touched, Children)}, Cache1}.

%% A lost line scores below one that is still there. The newer
%% parent that deletes the file would otherwise tie and win.
line_changes(Repo, Dir, From, Cand, To, Path, Line, Graph, Cache) ->
	case step_change(Repo, From, Cand, Path, Line, Cache) of
		{error, Cache1} ->
			{-1, Cache1};
		{{N, Path1, Line1}, Cache1} ->
			{Rest, Cache2} = line_rest(Repo, Dir, Cand, To, Path1, Line1,
				Graph, Cache1),
			{N + Rest, Cache2}
	end.

line_rest(_Repo, _Dir, To, To, _Path, _Line, _Graph, Cache) ->
	{0, Cache};
line_rest(Repo, Dir, Current, To, Path, Line, Graph, Cache) ->
	case candidates(Dir, Current, To, Graph) of
		[] ->
			{0, Cache};
		[Next] ->
			add_step(Repo, Dir, Current, Next, To, Path, Line, Graph, Cache);
		Many ->
			best_steps(Repo, Dir, Current, Many, To, Path, Line, Graph, Cache)
	end.

add_step(Repo, Dir, Current, Next, To, Path, Line, Graph, Cache) ->
	case step_change(Repo, Current, Next, Path, Line, Cache) of
		{error, Cache1} ->
			{-1, Cache1};
		{{N, Path1, Line1}, Cache1} ->
			{Rest, Cache2} = line_rest(Repo, Dir, Next, To, Path1, Line1,
				Graph, Cache1),
			{N + Rest, Cache2}
	end.

best_steps(Repo, Dir, Current, [Next|Rest], To, Path, Line, Graph, Cache) ->
	{Score, Cache1} = line_changes(Repo, Dir, Current, Next, To, Path, Line,
		Graph, Cache),
	best_steps(Repo, Dir, Current, Rest, To, Path, Line, Graph, Cache1,
		Score).

best_steps(_Repo, _Dir, _Current, [], _To, _Path, _Line, _Graph, Cache,
		Score) ->
	{Score, Cache};
best_steps(Repo, Dir, Current, [Next|Rest], To, Path, Line, Graph, Cache,
		Score) ->
	{Score1, Cache1} = line_changes(Repo, Dir, Current, Next, To, Path, Line,
		Graph, Cache),
	case Score1 > Score of
		true ->
			best_steps(Repo, Dir, Current, Rest, To, Path, Line, Graph,
				Cache1, Score1);
		false ->
			best_steps(Repo, Dir, Current, Rest, To, Path, Line, Graph,
				Cache1, Score)
	end.

step_change(Repo, From, To, Path, Line, Cache) ->
	case step(Repo, From, To, Path, Line, Cache) of
		{error, Cache1} ->
			{error, Cache1};
		{{ok, Path1, Line1}, Cache1} ->
			{N, Cache2} = changed(Repo, From, To, Path, Line, Path1, Line1,
				Cache1),
			{{N, Path1, Line1}, Cache2}
	end.

changed(_Repo, _From, _To, Path, Line, Path1, Line1, Cache)
		when Path =/= Path1; Line =/= Line1 ->
	{1, Cache};
changed(Repo, From, To, Path, Line, _Path1, _Line1, Cache) ->
	{Old, Cache1} = line_at(Repo, From, Path, Line, Cache),
	{New, Cache2} = line_at(Repo, To, Path, Line, Cache1),
	case Old =:= New of
		true ->
			{0, Cache2};
		false ->
			{1, Cache2}
	end.

line_at(Repo, Rev, Path, Line, Cache) ->
	Key = {text, Rev, Path, Line},
	case maps:find(Key, Cache) of
		{ok, Text} ->
			{Text, Cache};
		error ->
			Text = fetch_line(Repo, Rev, Path, Line),
			{Text, Cache#{Key => Text}}
	end.

fetch_line(Repo, Rev, Path, Line) ->
	case reverend_git:blob(Repo, Rev, Path) of
		{ok, Bin} ->
			nth_line(Bin, Line);
		error ->
			error
	end.

nth_line(Bin, Line) when is_binary(Bin), Line >= 1 ->
	nth_line(binary:split(Bin, <<"\n">>, [global]), Line);
nth_line([Text|_], 1) ->
	Text;
nth_line([_|Rest], N) when N > 1 ->
	nth_line(Rest, N - 1);
nth_line([], _) ->
	error.

skipped(A, B, Touched, Children) ->
	length([T || T <- Touched, between(A, T, B, Children)
		orelse between(B, T, A, Children)]).

between(A, Mid, B, Children) ->
	A =/= Mid andalso Mid =/= B andalso
		reachable(A, Mid, Children) andalso reachable(Mid, B, Children).

reachable(From, To, Nexts) ->
	reachable([From], To, Nexts, #{}).

reachable([To|_], To, _Nexts, _Seen) ->
	true;
reachable([Commit|Rest], To, Nexts, Seen) ->
	case maps:is_key(Commit, Seen) of
		true ->
			reachable(Rest, To, Nexts, Seen);
		false ->
			Next = maps:get(Commit, Nexts, []),
			reachable(Next ++ Rest, To, Nexts, Seen#{Commit => true})
	end;
reachable([], _To, _Nexts, _Seen) ->
	false.

ancestry(Repo, From, To, Cache) ->
	Key = {ancestry, From, To},
	case maps:find(Key, Cache) of
		{ok, Value} ->
			{Value, Cache};
		error ->
			Value = ancestry_fetch(Repo, From, To),
			{Value, Cache#{Key => Value}}
	end.

ancestry_fetch(Repo, From, To) ->
	case reverend_git:ancestry(Repo, From, To) of
		{ok, []} ->
			empty;
		{ok, Entries} ->
			{ok, graph(Entries)};
		error ->
			error
	end.

graph(Entries) ->
	Parents = maps:from_list(Entries),
	Children = lists:foldl(fun({Commit, Ps}, Acc) ->
		add_children(Commit, Ps, Acc)
	end, #{}, Entries),
	#{parents => Parents, children => Children}.

add_children(_Commit, [], Acc) ->
	Acc;
add_children(Commit, [Parent|Rest], Acc) ->
	add_children(Commit, Rest, maps:update_with(Parent,
		fun(Cs) -> Cs ++ [Commit] end, [Commit], Acc)).

last_touch(Repo, Rev, Path, Cache) ->
	Key = {last, Rev, Path},
	case maps:find(Key, Cache) of
		{ok, Value} ->
			{Value, Cache};
		error ->
			Value = case reverend_git:last_touch(Repo, Rev, Path) of
				{ok, Sha} ->
					Sha;
				error ->
					error
			end,
			{Value, Cache#{Key => Value}}
	end.

touches(Repo, Older, Newer, Path, Cache) ->
	Key = {touches, Older, Newer, Path},
	case maps:find(Key, Cache) of
		{ok, Value} ->
			{Value, Cache};
		error ->
			Value = case reverend_git:touches(Repo, Older, Newer, Path) of
				{ok, Shas} ->
					Shas;
				error ->
					error
			end,
			{Value, Cache#{Key => Value}}
	end.

%% A path-limited diff reports a rename as a delete plus an add,
%% so the name comes from name-status and the hunks from the blobs.
step(Repo, From, To, Path, Line, Cache) ->
	{Changes, Cache1} = changes(Repo, From, To, Cache),
	case Changes of
		error ->
			{error, Cache1};
		Map ->
			case maps:find(Path, Map) of
				error ->
					{{ok, Path, Line}, Cache1};
				{ok, deleted} ->
					{error, Cache1};
				{ok, modified} ->
					map_content(Repo, From, To, Path, Path, Line, Cache1);
				{ok, {rename, New}} ->
					map_content(Repo, From, To, Path, New, Line, Cache1)
			end
	end.

changes(Repo, From, To, Cache) ->
	Key = {changes, From, To},
	case maps:find(Key, Cache) of
		{ok, Changes} ->
			{Changes, Cache};
		error ->
			Changes = case reverend_git:changes(Repo, From, To) of
				{ok, Map} ->
					Map;
				error ->
					error
			end,
			{Changes, Cache#{Key => Changes}}
	end.

map_content(Repo, From, To, OldPath, NewPath, Line, Cache) ->
	{Hunks, Cache1} = hunks(Repo, From, To, OldPath, NewPath, Cache),
	case Hunks of
		error ->
			{error, Cache1};
		binary ->
			{error, Cache1};
		_ ->
			case apply_hunks(Line, Hunks) of
				error ->
					{error, Cache1};
				{ok, Line1} ->
					{{ok, NewPath, Line1}, Cache1}
			end
	end.

hunks(Repo, From, To, OldPath, NewPath, Cache) ->
	Key = {hunks, From, To, OldPath, NewPath},
	case maps:find(Key, Cache) of
		{ok, Hunks} ->
			{Hunks, Cache};
		error ->
			Hunks = fetch_hunks(Repo, From, To, OldPath, NewPath),
			{Hunks, Cache#{Key => Hunks}}
	end.

fetch_hunks(Repo, From, To, OldPath, NewPath) ->
	case reverend_git:diff_blobs(Repo, From, OldPath, To, NewPath) of
		error ->
			error;
		{ok, Diff} ->
			case {binary:match(Diff, <<"\nBinary files ">>),
					binary:match(Diff, <<"\nGIT binary patch">>)} of
				{nomatch, nomatch} ->
					parse_hunks(Diff);
				_ ->
					binary
			end
	end.

parse_hunks(Diff) ->
	parse_hunk_lines(binary:split(Diff, <<"\n">>, [global]), []).

parse_hunk_lines([], Acc) ->
	lists:reverse(Acc);
parse_hunk_lines([<<"@@ ", Rest/binary>>|Lines], Acc) ->
	{Body, RestLines} = hunk_body(Lines, []),
	parse_hunk_lines(RestLines, [{hunk_header(Rest), Body}|Acc]);
parse_hunk_lines([_|Lines], Acc) ->
	parse_hunk_lines(Lines, Acc).

hunk_body([<<"\\", _/binary>>|Lines], Acc) ->
	hunk_body(Lines, Acc);
hunk_body([<<C, _/binary>> = Line|Lines], Acc) when C =:= $+; C =:= $- ->
	hunk_body(Lines, [Line|Acc]);
hunk_body(Lines, Acc) ->
	{lists:reverse(Acc), Lines}.

hunk_header(Bin) ->
	<<"-", Rest/binary>> = Bin,
	{OldStart, Rest1} = number(Rest),
	{OldCount, Rest2} = count(Rest1),
	<<" ", "+", Rest3/binary>> = Rest2,
	{NewStart, Rest4} = number(Rest3),
	{NewCount, _} = count(Rest4),
	{OldStart, OldCount, NewStart, NewCount}.

count(<<$,, Rest/binary>>) ->
	number(Rest);
count(Rest) ->
	{1, Rest}.

apply_hunks(Line, Hunks) ->
	apply_hunks(Line, Hunks, 0).

apply_hunks(Line, [], Shift) ->
	{ok, Line + Shift};
apply_hunks(Line, [{{OldStart, 0, _NewStart, NewCount}, _}|Hunks], Shift) ->
	case Line > OldStart of
		true ->
			apply_hunks(Line, Hunks, Shift + NewCount);
		false ->
			{ok, Line + Shift}
	end;
apply_hunks(Line, [{{OldStart, _, _, _}, _}|_], Shift) when Line < OldStart ->
	{ok, Line + Shift};
apply_hunks(Line, [{{OldStart, OldCount, NewStart, NewCount}, Body}|_], _)
		when Line < OldStart + OldCount ->
	map_inside(Line - OldStart, NewStart, NewCount, Body);
apply_hunks(Line, [{{_, OldCount, _, NewCount}, _}|Hunks], Shift) ->
	apply_hunks(Line, Hunks, Shift + NewCount - OldCount).

%% Pair an edited line with the new line that still looks like it.
%% The header offset would send `keep` onto `INSERTED` when the
%% insert and the edit share one hunk.
map_inside(Index, NewStart, _NewCount, Body) ->
	Old = [Text || <<"-", Text/binary>> <- Body],
	New = [Text || <<"+", Text/binary>> <- Body],
	case maps:find(Index, pair_map(Old, New)) of
		{ok, NewIndex} ->
			{ok, NewStart + NewIndex};
		error ->
			error
	end.

pair_map([_], [_]) ->
	#{0 => 0};
pair_map(Old, New) ->
	Pairs = lists:sort(fun pair_order/2, [
		{score(A, B), AI, BI}
		|| {AI, A} <- enumerate(Old), {BI, B} <- enumerate(New)
	]),
	assign(Pairs, #{}, #{}, #{}).

pair_order({S1, A1, B1}, {S2, A2, B2}) ->
	{S1, -abs(A1 - B1), -A1} > {S2, -abs(A2 - B2), -A2}.

%% A line that only grows a prefix or a suffix is a weaker match
%% than a rewrite. A shared dot or indent is not a match.
score(Text, Text) ->
	{2, byte_size(Text)};
score(Old, New) ->
	score_text(strip(Old), strip(New)).

score_text(Text, Text) ->
	{2, byte_size(Text)};
score_text(Old, New) ->
	case shared(Old, New) of
		0 ->
			{0, 0};
		Shared ->
			case extended(Old, New) of
				true ->
					{0, Shared};
				false ->
					{1, Shared}
			end
	end.

%% File bytes need not be UTF-8, so only ASCII space and tab are trimmed.
strip(Text) ->
	Size = byte_size(Text),
	Start = strip_start(Text, 0, Size),
	End = strip_end(Text, Size, Start),
	binary:part(Text, Start, End - Start).

strip_start(Text, I, Size) when I < Size ->
	case binary:at(Text, I) of
		C when C =:= $\s; C =:= $\t ->
			strip_start(Text, I + 1, Size);
		_ ->
			I
	end;
strip_start(_Text, I, _Size) ->
	I.

strip_end(Text, I, Start) when I > Start ->
	case binary:at(Text, I - 1) of
		C when C =:= $\s; C =:= $\t ->
			strip_end(Text, I - 1, Start);
		_ ->
			I
	end;
strip_end(_Text, I, _Start) ->
	I.

shared(Old, New) ->
	Pref = common_prefix(Old, New),
	Suf = common_suffix(Old, New),
	case min(byte_size(Old), min(byte_size(New), Pref + Suf)) of
		0 ->
			0;
		Total ->
			case meaningful(Old, Pref, Suf) of
				true ->
					Total;
				false ->
					0
			end
	end.

meaningful(Old, Pref, Suf) ->
	Size = byte_size(Old),
	Suf1 = min(Suf, max(0, Size - Pref)),
	has_word(binary:part(Old, 0, Pref)) orelse
		has_word(binary:part(Old, Size - Suf1, Suf1)).

has_word(<<C, Rest/binary>>) ->
	word_byte(C) orelse has_word(Rest);
has_word(<<>>) ->
	false.

word_byte(C) when C >= $a, C =< $z; C >= $A, C =< $Z; C >= $0, C =< $9 ->
	true;
word_byte($_) ->
	true;
word_byte(C) when C >= 128 ->
	true;
word_byte(_) ->
	false.

%% The old line is the whole prefix or the whole suffix of a longer line.
extended(Old, New) ->
	Size = byte_size(Old),
	NewSize = byte_size(New),
	Size > 0 andalso NewSize > Size andalso
		(binary:part(New, 0, Size) =:= Old orelse
			binary:part(New, NewSize - Size, Size) =:= Old).

assign([{{0, 0}, _, _}|_], _, _, Acc) ->
	Acc;
assign([{_Score, Old, New}|Rest], UsedOld, UsedNew, Acc) ->
	case maps:is_key(Old, UsedOld) orelse maps:is_key(New, UsedNew) of
		true ->
			assign(Rest, UsedOld, UsedNew, Acc);
		false ->
			assign(Rest, UsedOld#{Old => true}, UsedNew#{New => true},
				Acc#{Old => New})
	end;
assign([], _, _, Acc) ->
	Acc.

enumerate(Lines) ->
	enumerate(Lines, 0).

enumerate([Line|Rest], N) ->
	[{N, Line}|enumerate(Rest, N + 1)];
enumerate([], _) ->
	[].

common_prefix(<<C, Old/binary>>, <<C, New/binary>>) ->
	1 + common_prefix(Old, New);
common_prefix(_, _) ->
	0.

common_suffix(Old, New) ->
	common_suffix(Old, New, byte_size(Old), byte_size(New)).

common_suffix(Old, New, OS, NS) when OS > 0, NS > 0 ->
	OS1 = OS - 1,
	NS1 = NS - 1,
	case binary:at(Old, OS1) =:= binary:at(New, NS1) of
		true ->
			1 + common_suffix(Old, New, OS1, NS1);
		false ->
			0
	end;
common_suffix(_, _, _, _) ->
	0.

line_html(Lines, Line, _Text)
		when is_integer(Line), Line >= 1, Line =< tuple_size(Lines) ->
	element(Line, Lines);
line_html(_Lines, _Line, Text) ->
	escape(Text).

row_path(del, #{old_path := Old}) ->
	Old;
row_path(_, #{new_path := undefined, old_path := Old}) ->
	Old;
row_path(_, #{new_path := New}) ->
	New.

class(add) -> <<"add">>;
class(del) -> <<"del">>;
class(ctx) -> <<"ctx">>.

notes_html(_Name, [], _Return, _Token) ->
	[];
notes_html(Name, Notes, Return, Token) ->
	[<<"<div class=\"notes\">">>,
		[note_html(Name, Note, Return, Token) || Note <- Notes],
		<<"</div>">>].

note_html(_Name, {N, error, _Rev, Text}, Return, Token) ->
	note_div([anchor(N), meta_ops(N)], Text, Return, Token, N);
note_html(Name, {N, When, Rev, Text}, Return, Token) ->
	note_div([anchor(N), <<" ">>, escape(When),
		<<" <a href=\"/">>, escape(Name), <<"/commit/">>, escape(Rev),
		<<"#comment-">>, id(N),
		<<"\">">>, escape(short_sha(Rev)), <<"</a>">>,
		meta_ops(N)],
		Text, Return, Token, N).

meta_ops(N) ->
	Id = id(N),
	[<<" <button type=\"button\" class=\"edit\">Edit</button>">>,
		<<" <button type=\"submit\" form=\"ops-">>, Id,
		<<"\" name=\"delete\" value=\"1\">Delete</button>">>].

note_div(Meta, Text, Return, Token, N) ->
	[<<"<div class=\"note\" id=\"comment-">>, id(N), <<"\">">>,
		<<"<p class=\"meta\">">>, Meta, <<"</p>">>,
		note_body(Text),
		note_forms(Return, Token, N, Text),
		<<"</div>">>].

note_body(deleted) ->
	<<"<p>[deleted]</p>">>;
note_body(Text) ->
	[<<"<p>">>, escape(Text), <<"</p>">>].

note_forms(Return, Token, N, Text) ->
	Id = id(N),
	[<<"<form id=\"ops-">>, Id, <<"\" class=\"ops\" method=\"post\" action=\"/comments\">">>,
		hidden(<<"token">>, Token),
		hidden(<<"comment">>, Id),
		hidden(<<"return">>, Return),
		<<"</form>">>,
		<<"<form hidden class=\"revise\" method=\"post\" action=\"/comments\">">>,
		hidden(<<"token">>, Token),
		hidden(<<"comment">>, Id),
		hidden(<<"return">>, Return),
		%% The parser drops one leading newline after <textarea>.
		<<"<textarea name=\"text\" rows=\"4\">\n">>, note_text(Text),
		<<"</textarea>">>,
		actions(<<"<button type=\"submit\">Save</button>">>, close_button(false)),
		<<"</form>">>].

note_text(deleted) ->
	<<>>;
note_text(Text) ->
	escape(Text).

id(N) ->
	integer_to_binary(N).

anchor(N) ->
	Id = id(N),
	[<<"<a href=\"#comment-">>, Id, <<"\">#comment-">>, Id, <<"</a>">>].

short_sha(Sha) when byte_size(Sha) >= 7 ->
	binary:part(Sha, 0, 7);
short_sha(Sha) ->
	Sha.

num(undefined) -> <<>>;
num(N) -> integer_to_binary(N).

comment_form(Name, Commit, Path, Side, Line, Return, Token, Open) ->
	[
		form_tag(Open),
		hidden(<<"token">>, Token),
		hidden(<<"project">>, Name),
		hidden(<<"commit">>, Commit),
		hidden(<<"path">>, Path),
		hidden(<<"side">>, Side),
		hidden(<<"line">>, integer_to_binary(Line)),
		hidden(<<"return">>, Return),
		<<"<textarea name=\"text\" rows=\"4\"></textarea>">>,
		actions(<<"<button type=\"submit\">Comment</button>">>, close_button(Open)),
		<<"</form>">>
	].

form_tag(true) ->
	<<"<form class=\"comment\" method=\"post\" action=\"/comments\">">>;
form_tag(false) ->
	<<"<form hidden class=\"comment\" method=\"post\" action=\"/comments\">">>.

actions(Submit, Close) ->
	[<<"<div class=\"actions\">">>, Submit, Close, <<"</div>">>].

%% A line with a comment keeps the form open.
close_button(true) ->
	[];
close_button(false) ->
	<<"<button type=\"button\" class=\"close\">Close</button>">>.

hidden(Name, Value) ->
	[<<"<input type=\"hidden\" name=\"">>, Name, <<"\" value=\"">>,
		escape(Value), <<"\"/>">>].

parse(Diff) ->
	%% binary:split keeps the empty piece after the final newline.
	Lines = drop_last_empty([trim_cr(Line)
		|| Line <- binary:split(Diff, <<"\n">>, [global])]),
	{Files, File, _} = lists:foldl(fun parse_line/2,
		{[], undefined, undefined}, Lines),
	lists:reverse(close_file(File, Files)).

drop_last_empty(Lines) ->
	case lists:reverse(Lines) of
		[<<>>|Rev] ->
			lists:reverse(Rev);
		_ ->
			Lines
	end.

parse_line(<<"diff --git ", Rest/binary>>, {Files, File, _}) ->
	{close_file(File, Files), git_header(new_file(), Rest), undefined};
parse_line(<<"rename from ", Rest/binary>>, {Files, File, Hunk}) when File =/= undefined ->
	{Files, File#{old_path => git_path(Rest)}, Hunk};
parse_line(<<"rename to ", Rest/binary>>, {Files, File, Hunk}) when File =/= undefined ->
	{Files, File#{new_path => git_path(Rest)}, Hunk};
parse_line(<<"copy from ", Rest/binary>>, {Files, File, Hunk}) when File =/= undefined ->
	{Files, File#{old_path => git_path(Rest)}, Hunk};
parse_line(<<"copy to ", Rest/binary>>, {Files, File, Hunk}) when File =/= undefined ->
	{Files, File#{new_path => git_path(Rest)}, Hunk};
parse_line(<<"@@ ", Rest/binary>>, {Files, File, _}) when File =/= undefined ->
	{Files, separate_hunk(File), hunk_starts(Rest)};
parse_line(<<"--- ", Rest/binary>>, {Files, File, undefined}) when File =/= undefined ->
	{Files, File#{old_path => clean_path(Rest, <<"a/">>)}, undefined};
parse_line(<<"+++ ", Rest/binary>>, {Files, File, undefined}) when File =/= undefined ->
	{Files, File#{new_path => clean_path(Rest, <<"b/">>)}, undefined};
parse_line(<<"Binary files ", _/binary>>, {Files, File, Hunk}) when File =/= undefined ->
	{Files, File#{binary => true}, Hunk};
parse_line(<<"GIT binary patch", _/binary>>, {Files, File, Hunk}) when File =/= undefined ->
	{Files, File#{binary => true}, Hunk};
parse_line(Line, {Files, File, {Old, New}}) ->
	case take_row(Line, Old, New) of
		skip ->
			{Files, File, {Old, New}};
		{Row, Old1, New1} ->
			{Files, File#{rows => [Row|maps:get(rows, File)]}, {Old1, New1}}
	end;
parse_line(_Line, Acc) ->
	Acc.

take_row(<<"\\", _/binary>>, _Old, _New) ->
	skip;
take_row(<<"+", Text/binary>>, Old, New) ->
	{#{kind => add, old => undefined, new => New, text => Text}, Old, New + 1};
take_row(<<"-", Text/binary>>, Old, New) ->
	{#{kind => del, old => Old, new => undefined, text => Text}, Old + 1, New};
take_row(<<" ", Text/binary>>, Old, New) ->
	{#{kind => ctx, old => Old, new => New, text => Text}, Old + 1, New + 1};
take_row(_, _Old, _New) ->
	skip.

%% The first hunk sits under the file heading. A later hunk gets a
%% blank row so the jump in line numbers is visible.
separate_hunk(File=#{rows := []}) ->
	File;
separate_hunk(File=#{rows := Rows}) ->
	File#{rows => [gap|Rows]}.

hunk_starts(Bin) ->
	<<"-", Rest/binary>> = Bin,
	{Old, Rest1} = number(Rest),
	Rest2 = skip_count(Rest1),
	<<" ", "+", Rest3/binary>> = Rest2,
	{New, _} = number(Rest3),
	{Old, New}.

number(Bin) ->
	number(Bin, 0).

number(<<C, Rest/binary>>, N) when C >= $0, C =< $9 ->
	number(Rest, N * 10 + C - $0);
number(Rest, N) ->
	{N, Rest}.

skip_count(<<$,, Rest/binary>>) ->
	{_, Rest1} = number(Rest),
	Rest1;
skip_count(Rest) ->
	Rest.

git_header(File, <<$", _/binary>> = Bin) ->
	{OldQuoted, Rest} = c_unquote(Bin),
	{NewQuoted, _} = c_unquote(trim_left(Rest)),
	File#{
		old_path => strip_prefix(OldQuoted, <<"a/">>),
		new_path => strip_prefix(NewQuoted, <<"b/">>)
	};
git_header(File, Bin) ->
	case split_same_path(Bin) of
		{Old, New} ->
			File#{old_path => Old, new_path => New};
		error ->
			File
	end.

%% Unquoted names that differ are filled in by rename or copy lines.
split_same_path(Bin) ->
	split_same_path(Bin, 0).

split_same_path(Bin, From) ->
	Size = byte_size(Bin),
	case From < Size andalso binary:match(Bin, <<" b/">>,
			[{scope, {From, Size - From}}]) of
		false ->
			error;
		nomatch ->
			error;
		{Pos, Len} ->
			Old = strip_prefix(binary:part(Bin, 0, Pos), <<"a/">>),
			New = binary:part(Bin, Pos + Len, Size - Pos - Len),
			case Old =:= New of
				true ->
					{Old, New};
				false ->
					split_same_path(Bin, Pos + 1)
			end
	end.

git_path(Bin) ->
	case decode_path(Bin) of
		<<"/dev/null">> ->
			undefined;
		Path ->
			Path
	end.

clean_path(Bin, Prefix) ->
	case decode_path(Bin) of
		<<"/dev/null">> ->
			undefined;
		Path ->
			strip_prefix(Path, Prefix)
	end.

%% Git C-quotes unusual bytes. A trailing tab ends an unquoted
%% name that contains a space.
decode_path(<<$", _/binary>> = Bin) ->
	{Path, _} = c_unquote(Bin),
	Path;
decode_path(Bin) ->
	strip_tab(Bin).

strip_tab(Bin) ->
	Size = byte_size(Bin),
	case Bin of
		<<Path:(Size - 1)/binary, $\t>> when Size >= 1 ->
			Path;
		_ ->
			Bin
	end.

c_unquote(<<$", Rest/binary>>) ->
	c_chars(Rest, <<>>).

c_chars(<<$", Rest/binary>>, Acc) ->
	{Acc, Rest};
c_chars(<<$\\, C, Rest/binary>>, Acc) when C >= $0, C =< $7 ->
	{Byte, Rest1} = octal(Rest, C - $0, 1),
	c_chars(Rest1, <<Acc/binary, Byte>>);
c_chars(<<$\\, C, Rest/binary>>, Acc) ->
	c_chars(Rest, <<Acc/binary, (escaped(C))>>);
c_chars(<<C, Rest/binary>>, Acc) ->
	c_chars(Rest, <<Acc/binary, C>>);
c_chars(<<>>, Acc) ->
	{Acc, <<>>}.

octal(<<C, Rest/binary>>, N, Count) when C >= $0, C =< $7, Count < 3 ->
	octal(Rest, N * 8 + (C - $0), Count + 1);
octal(Rest, N, _Count) ->
	{N, Rest}.

escaped($a) -> 7;
escaped($b) -> $\b;
escaped($t) -> $\t;
escaped($n) -> $\n;
escaped($v) -> $\v;
escaped($f) -> $\f;
escaped($r) -> $\r;
escaped($") -> $";
escaped($\\) -> $\\;
escaped(C) -> C.

strip_prefix(Path, Prefix) ->
	Size = byte_size(Prefix),
	case Path of
		<<Prefix:Size/binary, Rest/binary>> ->
			Rest;
		_ ->
			Path
	end.

trim_left(<<" ", Rest/binary>>) ->
	trim_left(Rest);
trim_left(Bin) ->
	Bin.

trim_cr(Bin) ->
	string:trim(Bin, trailing, "\r").

new_file() ->
	#{
		old_path => undefined,
		new_path => undefined,
		binary => false,
		rows => []
	}.

close_file(undefined, Files) ->
	Files;
close_file(#{old_path := undefined, new_path := undefined}, Files) ->
	Files;
close_file(File, Files) ->
	[finalize(File)|Files].

finalize(File = #{old_path := Old, new_path := New, rows := Rows}) ->
	Path = case New of
		undefined -> Old;
		_ -> New
	end,
	File#{path => Path, rows => lists:reverse(Rows)}.

lang(Path) ->
	case filename:basename(Path) of
		<<"Makefile">> -> <<"makefile">>;
		<<"makefile">> -> <<"makefile">>;
		Name ->
			ext_lang(filename:extension(Name))
	end.

ext_lang(<<$., Ext/binary>>) ->
	ext_lang(string:lowercase(Ext));
ext_lang(<<"erl">>) -> <<"erlang">>;
ext_lang(<<"hrl">>) -> <<"erlang">>;
ext_lang(<<"es">>) -> <<"erlang">>;
ext_lang(<<"c">>) -> <<"c">>;
ext_lang(<<"h">>) -> <<"c">>;
ext_lang(<<"cpp">>) -> <<"cpp">>;
ext_lang(<<"cc">>) -> <<"cpp">>;
ext_lang(<<"hpp">>) -> <<"cpp">>;
ext_lang(<<"py">>) -> <<"python">>;
ext_lang(<<"js">>) -> <<"javascript">>;
ext_lang(<<"css">>) -> <<"css">>;
ext_lang(<<"html">>) -> <<"html">>;
ext_lang(<<"xml">>) -> <<"xml">>;
ext_lang(<<"sh">>) -> <<"sh">>;
ext_lang(<<"mk">>) -> <<"makefile">>;
ext_lang(<<"asciidoc">>) -> <<"asciidoc">>;
ext_lang(<<"adoc">>) -> <<"asciidoc">>;
ext_lang(_) -> undefined.

escape(Bin) ->
	Bin1 = binary:replace(Bin, <<"&">>, <<"&amp;">>, [global]),
	Bin2 = binary:replace(Bin1, <<"<">>, <<"&lt;">>, [global]),
	Bin3 = binary:replace(Bin2, <<">">>, <<"&gt;">>, [global]),
	binary:replace(Bin3, <<"\"">>, <<"&quot;">>, [global]).
