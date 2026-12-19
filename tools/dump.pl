:- use_module(library(lists)).
:- use_module(library(iso_ext)).
dump(Preds) :- forall(member(N/A, Preds), dump1(N, A)).
dump1(N, A) :-
    functor(T, N, A),
    catch(findall(T-R, call_with_inference_limit(T, 1000000, R), L), E, L = [error(E)]),
    write('== '), writeq(N/A), nl,
    forall(member(X, L), (copy_term(X, Y), term_variables(Y, Vs), name_vars(Vs, 0), writeq(Y), nl)).
name_vars([], _).
name_vars(['$VAR'(I)|Vs], I) :- J is I + 1, name_vars(Vs, J).
