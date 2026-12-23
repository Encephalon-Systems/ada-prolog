X = f(Y, "ab", 'it''s', [1,2|T]).
X is 7/2 + 2**3, Y is 4/2, Z is 1.0e20, W is 0.00001.
atom_length('héllo', N), sub_atom('héllo', 1, 2, _, S).
append(X, Y, [1,2]).
catch(foo(1), E, true).
catch(atom_length(X, _), E, true).
catch(X is a + 1, E, true).
findall(X-Y, member(X-Y, [b-1, a-2, c-3]), L), msort(L, M), keysort(L, K).
bagof(X, member(X-Y, [1-a, 2-b, 3-a]), L).
setof(X, Y^member(X-Y, [3-a, 1-b, 3-c]), L).
call_with_inference_limit(member(X, [a,b]), 1000, R).
call_with_inference_limit(length(L, N), 5, R).
writeq([(a:-b), - (1), -(-(1)), 1 - -1, (is)/2, 'hello world', [], '[]', "x"]), nl.
format("~a has ~d items~n", [list, 3]).
between(1, 3, X), X > 1.
atom_codes(A, "abc"), atom_chars(B, [x, y]), number_codes(N, "42").
X = "abc", is_list(X).
(member(X, [1,2,3]), X > 1 -> Y = yes ; Y = no).
\+ member(z, [a,b]).
sort(0, @>=, [1,3,2,3], L).
length(L, 2), L = [a|_].
copy_term(f(X, Y, X), C).
T =.. [point, 1, 2], functor(T, N, A), arg(2, T, V).
atomic_list_concat([a, b, c], '-', A), atomic_list_concat(Parts, '-', 'x-y-z').
phrase(([a], [b]), [a, b]).
assertz(cnt(0)), retract(cnt(C)), C1 is C + 1, assertz(cnt(C1)), cnt(V).
X is -9223372036854775807 - 1, Y is X mod -1, catch(Z is X // -1, E, true).
A is 1 >> 64, B is -1 >> 64, C is 8 >> -1, D is -1 << 63, catch(F is 1 << 63, E, true).
A is 3^39, B is 2**3, C is gcd(-4, 6), D is -7 div 2, catch(F is 0^(-1), E, true).
atom_codes(A, [104, 233, 0x1F600]), atom_length(A, N), atom_codes(A, Cs).
writeq(['a\nb', 'don''t', '', '.', a+'B', [], '{}', '\x01\']), nl.
op(700, xfx, ===>), op(0, xfx, ===>), findall(P-T, current_op(P, T, -), L), msort(L, M).
X = [5.0e-324, 4.9e-324, 1.0e-6, 0.00001, 1.0e15, 1.0e16, -2.5, 0.1, 1.7976931348623157e308].
catch(term_to_atom(T, 'a b'), error(E, _), true).
catch(asserta(append(a,b,c)), E1, true), catch(retract(append(_,_,_)), E2, true), catch(clause(member(_,_), _), E3, true).
retractall(rc(_)), \+ rc(_), assertz(rc(1)), assertz(rc(2)), assertz(rc(1)), retractall(rc(1)), findall(X, rc(X), L).
catch(retractall(atom_length(_,_)), E1, true), catch(retractall(_), E2, true), catch(retractall(3), E3, true).
assertz(ab(1)), abolish(ab/1), catch(ab(_), E, true).
assertz(rb(1)), \+ retract((rb(1) :- 4)), retract((rb(X) :- true)).
assertz(ap(1)), assertz(ap(2)), findall(X, (ap(X), Y is X + 10, asserta(ap(Y))), L), findall(Z, ap(Z), M).
findall(X, (retract(ap(X)), X < 10, Y is X + 20, asserta(ap(Y))), L), findall(X-B, (clause(ap(X), B), asserta(ap(0))), M).
X = (\+ is(a, b, c)), Y = (\+ is(a, b)), Z = (- is(a, b)), W = (\+ =(a, b)), V = (\+ mod(a, b)).
X = -((a, b)), Y = -((a is b)), Z = \+((a, b)), writeq(X-Y-Z), nl.
catch(term_to_atom(T, 'p zz q'), E, true), (var(E) -> R0 = parsed ; R0 = error), op(700, xfx, zz), term_to_atom(U, 'p zz q'), U =.. L, op(0, xfx, zz), catch(term_to_atom(V, 'p zz q'), F, true), (var(F) -> R1 = parsed ; R1 = error).
