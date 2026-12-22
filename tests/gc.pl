% Garbage collector tests (tests/run.sh). Every construct that keeps cells
% alive across a collection; run with ADAPROLOG_GC_THRESHOLD=1 (collect at
% every goal) and with collection off, and the outputs must agree.
nat(0).
nat(N) :- nat(M), N is M + 1.
mklist(0, []) :- !.
mklist(N, [f(N, X, X)|T]) :- N1 is N - 1, mklist(N1, T).
sum([], 0).
sum([f(N, _, _)|T], S) :- sum(T, S0), S is S0 + N.
member2(X, [X|_]).
member2(X, [_|T]) :- member2(X, T).
churn(0) :- !.
churn(N) :- _ = g(N, [N, N, N]), N1 is N - 1, churn(N1).
:- dynamic(fact/2).
gen(X) :- member2(X, [1, 2, 3, 4]), churn(500).

t(1) :- mklist(2000, L), churn(5000), sum(L, S), write(S), nl.
t(2) :- findall(X-Y, (member2(X, [a,b,c]), nat(Y), Y > 2, churn(300), (Y >= 5 -> ! ; true)), L), write(L), nl.
t(3) :- catch((mklist(100, L), churn(3000), throw(ball(L, Z))), ball(L2, Z2), (length(L2, N), write(caught(N, Z2)), nl)), var(Z) -> true ; true.
t(4) :- X = h(A, B), churn(2000), A = 1, churn(2000), B = [A|C], churn(500), C = [], write(X), nl.
t(5) :- (member2(X, [1,2,3,4,5]), churn(1000), X > 3 -> write(first(X)) ; write(none)), nl.
t(6) :- forall(member2(X, [p,q,r]), (assertz(fact(X, [X, X])), churn(1500))), findall(K-V, fact(K, V), L), write(L), nl.
t(7) :- setof(N-L, (member2(N, [3,1,2]), mklist(N, L0), churn(800), length(L0, L)), R), write(R), nl.
t(8) :- nb_setval(k, big(1, 2)), churn(3000), nb_getval(k, V), write(V), nl.
t(9) :- length(L, 3), churn(2000), L = [a|_], copy_term(L, L2), churn(2000), write(L-L2), nl.
t(10) :- X = s(_), (X = s(1), churn(3000), fail ; churn(3000), write(X)), nl.
t(11) :- \+ (churn(2000), fail), atom_codes(A, "abc"), churn(2000), atom_length(A, N), write(A/N), nl.
t(12) :- catch(call_with_inference_limit(churn(100000), 20000, R), E, (write(e(E)), nl)), write(r(R)), nl.
t(13) :- findall(S, (nat(N), N > 0, mklist(N, L), churn(200), sum(L, S), (N >= 8 -> ! ; true)), Ss), write(Ss), nl.
t(14) :- bagof(X, member2(X, [z, y, x]), Xs), churn(4000), msort(Xs, S), write(S), nl.

% Nested runs that resume, and cuts back to where a nested run began.
t(15) :- findall(X-Y, (gen(X), churn(300), Y = f(X, [X]), churn(300)), L), write(L), nl.
t(16) :- forall(gen(X), (churn(400), X > 0)), write(ok), nl.
t(17) :- findall(Z, (member2(A, [a, b]), call((gen(Z0), churn(200), !)), Z = A-Z0, churn(200)), L), write(L), nl.
t(18) :- findall(B, (between(1, 3, I), bagof(J-K, (member2(J, [x, y]), churn(300), K = I), B)), L), write(L), nl.
t(19) :- catch((gen(X), churn(400), X >= 3, throw(found(X, h(X)))), found(_, V), true), write(V), nl.
t(20) :- findall(X, (gen(X), \+ \+ (churn(500), X > 1)), L), write(L), nl.

main :- forall(between(1, 20, I), (write(I), write(': '), (catch(t(I), E, (write(ex(E)), nl)) -> true ; write(failed), nl))), statistics(garbage_collection, [G|_]), (G > 0 -> write(collected) ; write(not_collected)), nl.

% 3M iterations allocate ~90M cells: past the 64M-cell heap without
% collection, a few hundred cells with it.
long :- churn(3000000), write(long_loop_done), nl.
