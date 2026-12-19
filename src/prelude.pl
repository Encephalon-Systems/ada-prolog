% The prelude: library predicates written in Prolog. It is compiled into
% the executable (see Prolog.Prelude); a user file that defines one of
% these predicates replaces the library version.

% --- lists -----------------------------------------------------------

append([], L, L).
append([H|T], L, [H|R]) :- append(T, L, R).

append(Ls, L) :- '$append_all'(Ls, L).
'$append_all'([], []).
'$append_all'([L|Ls], As) :- append(L, Ws, As), '$append_all'(Ls, Ws).

member(X, [X|_]).
member(X, [_|T]) :- member(X, T).

memberchk(X, L) :- member(X, L), !.

reverse(L, R) :- '$reverse'(L, [], R).
'$reverse'([], A, A).
'$reverse'([H|T], A, R) :- '$reverse'(T, [H|A], R).

nth0(I, L, E) :- integer(I), !, I >= 0, '$nth'(I, L, E).
nth0(I, L, E) :- var(I), '$nth_enum'(L, E, 0, I).
nth1(I, L, E) :- integer(I), !, I >= 1, I0 is I - 1, '$nth'(I0, L, E).
nth1(I, L, E) :- var(I), '$nth_enum'(L, E, 1, I).
'$nth'(0, [E|_], E) :- !.
'$nth'(I, [_|T], E) :- I1 is I - 1, '$nth'(I1, T, E).
'$nth_enum'([E|_], E, B, B).
'$nth_enum'([_|T], E, B0, B) :- B1 is B0 + 1, '$nth_enum'(T, E, B1, B).

last([X|Xs], L) :- '$last'(Xs, X, L).
'$last'([], L, L).
'$last'([X|Xs], _, L) :- '$last'(Xs, X, L).

select(X, [X|T], T).
select(X, [H|T], [H|R]) :- select(X, T, R).
selectchk(X, L, R) :- select(X, L, R), !.
select(X, Xs, Y, Ys) :- '$select4'(Xs, X, Y, Ys).
'$select4'([X|T], X, Y, [Y|T]).
'$select4'([H|T], X, Y, [H|T2]) :- '$select4'(T, X, Y, T2).

exclude(_, [], []).
exclude(P, [X|Xs], R) :-
    ( call(P, X) -> R = R1 ; R = [X|R1] ), exclude(P, Xs, R1).
include(_, [], []).
include(P, [X|Xs], R) :-
    ( call(P, X) -> R = [X|R1] ; R = R1 ), include(P, Xs, R1).
partition(_, [], [], []).
partition(P, [X|Xs], I, E) :-
    ( call(P, X) -> I = [X|I1], E = E1 ; I = I1, E = [X|E1] ),
    partition(P, Xs, I1, E1).

maplist(_, []).
maplist(G, [A|As]) :- call(G, A), maplist(G, As).
maplist(_, [], []).
maplist(G, [A|As], [B|Bs]) :- call(G, A, B), maplist(G, As, Bs).
maplist(_, [], [], []).
maplist(G, [A|As], [B|Bs], [C|Cs]) :- call(G, A, B, C), maplist(G, As, Bs, Cs).
maplist(_, [], [], [], []).
maplist(G, [A|As], [B|Bs], [C|Cs], [D|Ds]) :-
    call(G, A, B, C, D), maplist(G, As, Bs, Cs, Ds).

foldl(G, L, V0, V) :- '$foldl'(L, G, V0, V).
'$foldl'([], _, V, V).
'$foldl'([X|Xs], G, V0, V) :- call(G, X, V0, V1), '$foldl'(Xs, G, V1, V).
foldl(G, L1, L2, V0, V) :- '$foldl'(L1, L2, G, V0, V).
'$foldl'([], [], _, V, V).
'$foldl'([X|Xs], [Y|Ys], G, V0, V) :-
    call(G, X, Y, V0, V1), '$foldl'(Xs, Ys, G, V1, V).

sum_list(L, S) :- '$sum_list'(L, 0, S).
'$sum_list'([], S, S).
'$sum_list'([X|Xs], S0, S) :- S1 is S0 + X, '$sum_list'(Xs, S1, S).
sumlist(L, S) :- sum_list(L, S).

max_list([X|Xs], M) :- '$max_list'(Xs, X, M).
'$max_list'([], M, M).
'$max_list'([X|Xs], M0, M) :- M1 is max(M0, X), '$max_list'(Xs, M1, M).
min_list([X|Xs], M) :- '$min_list'(Xs, X, M).
'$min_list'([], M, M).
'$min_list'([X|Xs], M0, M) :- M1 is min(M0, X), '$min_list'(Xs, M1, M).

max_member(M, L) :- '$max_member'(L, M).
'$max_member'([X|Xs], M) :- '$max_member_'(Xs, X, M).
'$max_member_'([], M, M).
'$max_member_'([X|Xs], M0, M) :-
    ( X @> M0 -> '$max_member_'(Xs, X, M) ; '$max_member_'(Xs, M0, M) ).
min_member(M, L) :- '$min_member'(L, M).
'$min_member'([X|Xs], M) :- '$min_member_'(Xs, X, M).
'$min_member_'([], M, M).
'$min_member_'([X|Xs], M0, M) :-
    ( X @< M0 -> '$min_member_'(Xs, X, M) ; '$min_member_'(Xs, M0, M) ).

numlist(L, H, []) :- L > H, !.
numlist(L, H, [L|T]) :- L1 is L + 1, numlist(L1, H, T).

delete([], _, []).
delete([X|Xs], Y, R) :-
    ( X \= Y -> R = [X|R1] ; R = R1 ), delete(Xs, Y, R1).

subtract([], _, []).
subtract([X|Xs], Ys, R) :-
    ( memberchk(X, Ys) -> R = R1 ; R = [X|R1] ), subtract(Xs, Ys, R1).
intersection([], _, []).
intersection([X|Xs], Ys, R) :-
    ( memberchk(X, Ys) -> R = [X|R1] ; R = R1 ), intersection(Xs, Ys, R1).
union([], L, L).
union([X|Xs], Ys, R) :-
    ( memberchk(X, Ys) -> R = R1 ; R = [X|R1] ), union(Xs, Ys, R1).

list_to_set(L, S) :- '$list_to_set'(L, [], S).
'$list_to_set'([], _, []).
'$list_to_set'([X|Xs], Seen, R) :-
    ( '$memberchk_eq'(X, Seen) -> R = R1 ; R = [X|R1] ),
    '$list_to_set'(Xs, [X|Seen], R1).
'$memberchk_eq'(X, [Y|Ys]) :- ( X == Y -> true ; '$memberchk_eq'(X, Ys) ).

permutation([], []).
permutation(L, [X|Xs]) :- select(X, L, R), permutation(R, Xs).

flatten(List, Flat) :- '$flatten'(List, [], Flat0), !, Flat = Flat0.
'$flatten'(V, T, [V|T]) :- var(V), !.
'$flatten'([], T, T) :- !.
'$flatten'([H|Rest], T, Flat) :- !,
    '$flatten'(H, Flat1, Flat), '$flatten'(Rest, T, Flat1).
'$flatten'(A, T, [A|T]).

pairs_keys_values([], [], []).
pairs_keys_values([K-V|T], [K|Ks], [V|Vs]) :- pairs_keys_values(T, Ks, Vs).
pairs_keys([], []).
pairs_keys([K-_|T], [K|Ks]) :- pairs_keys(T, Ks).
pairs_values([], []).
pairs_values([_-V|T], [V|Vs]) :- pairs_values(T, Vs).

predsort(P, L, Sorted) :-
    length(L, N),
    ( N < 2 -> '$predsort_dedup'(L, Sorted)
    ; '$predsort'(P, N, L, _, Sorted1), Sorted = Sorted1 ).
'$predsort_dedup'(L, L).
'$predsort'(P, 2, [X1,X2|L], L, R) :- !,
    call(P, Delta, X1, X2), '$sort2'(Delta, X1, X2, R).
'$predsort'(_, 1, [X|L], L, [X]) :- !.
'$predsort'(_, 0, L, L, []) :- !.
'$predsort'(P, N, L1, L3, R) :-
    N1 is N // 2, plus(N1, N2, N),
    '$predsort'(P, N1, L1, L2, R1), '$predsort'(P, N2, L2, L3, R2),
    '$predmerge'(P, R1, R2, R).
'$sort2'(<, X1, X2, [X1,X2]).
'$sort2'(=, X1, _, [X1]).
'$sort2'(>, X1, X2, [X2,X1]).
'$predmerge'(_, [], R, R) :- !.
'$predmerge'(_, R, [], R) :- !.
'$predmerge'(P, [H1|T1], [H2|T2], Result) :-
    call(P, Delta, H1, H2), !,
    '$predmerge_'(Delta, P, H1, H2, T1, T2, Result).
'$predmerge_'(<, P, H1, H2, T1, T2, [H1|R]) :- '$predmerge'(P, T1, [H2|T2], R).
'$predmerge_'(=, P, H1, _, T1, T2, [H1|R]) :- '$predmerge'(P, T1, T2, R).
'$predmerge_'(>, P, H1, H2, T1, T2, [H2|R]) :- '$predmerge'(P, [H1|T1], T2, R).

% --- all-solutions ---------------------------------------------------

_ ^ G :- call(G).

bagof(Templ, Goal0, List) :-
    '$strip_carets'(Goal0, Goal, Ex),
    term_variables(Templ+Ex, Bound),
    term_variables(Goal, GoalVars),
    '$free_vars'(GoalVars, Bound, Witness),
    (   Witness == []
    ->  findall(Templ, Goal, List), List \== []
    ;   W =.. ['$w'|Witness],
        findall(W-Templ, Goal, Pairs), Pairs \== [],
        keysort(Pairs, Sorted),
        '$bag_groups'(Sorted, Groups),
        member(W-List, Groups)
    ).

setof(Templ, Goal, Set) :- bagof(Templ, Goal, List), sort(List, Set).

'$strip_carets'(G, G, []) :- var(G), !.
'$strip_carets'(V^G0, G, V+Ex) :- !, '$strip_carets'(G0, G, Ex).
'$strip_carets'(_:G0, G, Ex) :- !, '$strip_carets'(G0, G, Ex).
'$strip_carets'(G, G, []).

'$free_vars'([], _, []).
'$free_vars'([V|Vs], Bound, R) :-
    (   '$memberchk_eq'(V, Bound) -> R = R1 ; R = [V|R1] ),
    '$free_vars'(Vs, Bound, R1).

'$bag_groups'([], []).
'$bag_groups'([K-V|T], [K-[V|Vs]|Gs]) :-
    '$bag_same'(K, T, Vs, Rest), '$bag_groups'(Rest, Gs).
'$bag_same'(K, [K1-V|T], [V|Vs], Rest) :-
    K1 =@= K, !, K1 = K, '$bag_same'(K, T, Vs, Rest).
'$bag_same'(_, L, [], L).

A =@= B :- \+ \+ '$variant'(A, B).
A \=@= B :- \+ A =@= B.
'$variant'(A, B) :-
    copy_term(A, A1), copy_term(B, B1),
    term_variables(A1, V1), term_variables(B1, V2),
    length(V1, N), length(V2, N),
    A1 = B1, '$all_distinct_vars'(V1).
'$all_distinct_vars'(Vs) :- '$distinct'(Vs, []).
'$distinct'([], _).
'$distinct'([V|Vs], Seen) :-
    var(V), \+ '$memberchk_eq'(V, Seen), '$distinct'(Vs, [V|Seen]).

aggregate_all(count, G, C) :- !, findall(x, G, L), length(L, C).
aggregate_all(sum(E), G, S) :- !, findall(E, G, L), sum_list(L, S).
aggregate_all(max(E), G, M) :- !, findall(E, G, L), L \== [], max_list(L, M).
aggregate_all(min(E), G, M) :- !, findall(E, G, L), L \== [], min_list(L, M).
aggregate_all(bag(E), G, L) :- !, findall(E, G, L).
aggregate_all(set(E), G, S) :- findall(E, G, L), sort(L, S).

% --- grammar rules ---------------------------------------------------

dcg_translate_rule((H, PB --> B), (H1 :- Body)) :- !,
    '$dcg_head'(H, S0, S, H1),
    '$dcg_body'(B, S0, S1, B1),
    '$dcg_terminals'(PB, S, S1, B2),
    Body = (B1, B2).
dcg_translate_rule((H --> B), (H1 :- B1)) :-
    '$dcg_head'(H, S0, S, H1),
    '$dcg_body'(B, S0, S, B1).

'$dcg_head'(H, S0, S, H1) :- H =.. L, append(L, [S0, S], L1), H1 =.. L1.

'$dcg_body'(V, S0, S, phrase(V, S0, S)) :- var(V), !.
'$dcg_body'((A, B), S0, S, (A1, B1)) :- !,
    '$dcg_body'(A, S0, S1, A1), '$dcg_body'(B, S1, S, B1).
'$dcg_body'((A ; B), S0, S, (A1 ; B1)) :- !,
    '$dcg_body'(A, S0, S, A1), '$dcg_body'(B, S0, S, B1).
'$dcg_body'((A | B), S0, S, (A1 ; B1)) :- !,
    '$dcg_body'(A, S0, S, A1), '$dcg_body'(B, S0, S, B1).
'$dcg_body'((A -> B), S0, S, (A1 -> B1)) :- !,
    '$dcg_body'(A, S0, S1, A1), '$dcg_body'(B, S1, S, B1).
'$dcg_body'(\+ A, S0, S, (\+ A1, S0 = S)) :- !, '$dcg_body'(A, S0, _, A1).
'$dcg_body'({}, S0, S, S0 = S) :- !.
'$dcg_body'({G}, S0, S, (G, S0 = S)) :- !.
'$dcg_body'(!, S0, S, (!, S0 = S)) :- !.
'$dcg_body'([], S0, S, S0 = S) :- !.
'$dcg_body'(L, S0, S, S0 = L1) :- is_list(L), !, append(L, S, L1).
'$dcg_body'(call(G), S0, S, call(G, S0, S)) :- !.
'$dcg_body'(NT, S0, S, G) :- '$dcg_head'(NT, S0, S, G).

'$dcg_terminals'(L, S0, S, S0 = L1) :- append(L, S, L1).

phrase(G, L) :- phrase(G, L, []).
phrase(G, L, R) :- '$dcg_body'(G, S0, S, Goal), S0 = L, S = R, call(Goal).
