% Compiled by tests/run.sh; every goal in tests/compile_goals.txt must
% give the same output compiled as interpreted.
:- op(700, xfx, ===>).
:- op(200, xfy, ^^).
:- op(0, xfx, =@=).
:- dynamic(counter/1).
:- multifile(hook/1).
:- dynamic(rule/2).
rule(f(X, g(Y)), [X, 2.5|Y]) :- X > 1, Y = [z], !.
rule(same(X, X), "s") :- true ; fail.
:- set_prolog_flag(double_quotes, codes).
counter(0).
color(red). color(green). color(blue).
num(1, 2.5). num(-3, 0.1). num(9223372036854775807, -0.0).
num(-9223372036854775808, 5.0e-324). num(0, 1.7976931348623157e308).
odd('it''s', 'a\nb', '', [], '[]', {}, 'héllo').
str("abc", `xy`).
app([], L, L).
app([H|T], L, [H|R]) :- app(T, L, R).
nrev([], []).
nrev([H|T], R) :- nrev(T, RT), app(RT, [H], R).
p(f(X, g(Y, X)), Y) :- X ===> Y ; true.
X ===> Y :- X == Y.
same(X, X).
pair(X-Y, Y-X).
deep(f(g(h(i(j(k(l(m(n(o(p(q(r(s(t(u(v(w(x(y(z(a1(b1(c1(d1(e1(Z)))))))))))))))))))))))))), Z).
long([a,b,c,d,e,f,g,h,i,j,k,l,m,n,o,p,q,r,s,t,u,v,w,x,y,z,a1,b1,c1,d1|T], T).
first([X|_], X).
max(X, Y, Z) :- ( X >= Y -> Z = X ; Z = Y ).
classify(X, C) :- X < 0, !, C = negative.
classify(0, zero) :- !.
classify(_, positive).
safe(G, R) :- catch(G, E, (R = caught(E))), ( var(R) -> R = ok ; true ).
neg(X) :- \+ color(X).
count(N) :- findall(C, color(C), L), length(L, N).
a ^^ b.
:- initialization((write(started), nl)).
:- initialization(assertz(counter(1))).
