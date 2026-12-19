with Prolog.Atoms;    use Prolog.Atoms;
with Prolog.Database;
with Prolog.Terms;    use Prolog.Terms;

--  Support for programs compiled by Prolog.Compiler. Generated code calls
--  these to match clause heads, build clause bodies and register its
--  predicates with the database; the engine then runs them like any
--  other clauses.
package Prolog.Runtime is

   subtype LLI is Long_Long_Integer;

   --  Atoms ----------------------------------------------------------------

   --  The compiler numbers the atoms a program uses; Set_Atom interns them
   --  when the program starts.
   type Atom_Map is array (Positive range <>) of Atom_Id;
   type Atom_Map_Access is access Atom_Map;
   Atoms : Atom_Map_Access;

   procedure Set_Atom_Count (N : Natural);
   procedure Set_Atom (K : Positive; Name : String);

   function A (K : Positive) return Atom_Id is (Atoms (K)) with Inline;
   function C (K : Positive) return Cell is (Mk_Atom (Atoms (K))) with Inline;

   --  Head matching ------------------------------------------------------

   function Get_Atom (X : Cell; Atom : Atom_Id) return Boolean;
   function Get_Int (X : Cell; I : LLI) return Boolean;
   function Get_Float (X : Cell; F : Long_Float) return Boolean;
   --  Unify X with a constant, binding X if it is a variable.

   type Match_Mode is (No_Match, Read, Write);

   procedure Get_Struct
     (X : Cell; Name : Atom_Id; N : Positive; S : out Cell;
      Mode : out Match_Mode);
   --  Read: X is already Name/N; match its arguments, Arg (S, I).
   --  Write: X was a variable and is now bound to a new structure S;
   --  fill in its arguments with Set_Arg. No_Match: fail.

   --  Fact tables --------------------------------------------------------

   --  Facts whose arguments are all atomic are kept as data, one row per
   --  clause.
   type Value_Kind is (V_Atom, V_Int, V_Float);
   type Value is record
      Kind : Value_Kind := V_Atom;
      Atom : Natural := 0;            --  program atom number
      Int  : LLI := 0;
      Flt  : Long_Float := 0.0;
   end record;
   type Fact_Table is array (Positive range <>, Positive range <>) of Value;

   function Match_Fact
     (Goal : Cell; Table : Fact_Table; Row : Positive; Body_T : out Cell)
     return Boolean;
   --  Clause code for a fact table: unify Goal's arguments with row Row;
   --  the body is true.

   --  Registration -------------------------------------------------------

   procedure Define
     (Name          : Atom_Id;
      Arity         : Natural;
      Count         : Natural;
      Code          : Prolog.Database.Clause_Code;
      Dynamic       : Boolean := False;
      Multifile     : Boolean := False;
      Discontiguous : Boolean := False;
      File          : String := "");
   --  Replace any definition of Name/Arity with the Count compiled
   --  clauses. Each clause's term (for clause/2, listing/1 and retract/1)
   --  comes from running its code on a goal of fresh variables. A dynamic
   --  predicate's clauses are stored as terms only and interpreted, since
   --  assert and retract change them.

   procedure Add_Initialization (Goal : Cell);
   function Run_Initialization return Boolean;
   --  Run the recorded initialization/1 goals in order; False if any
   --  failed or raised an exception.

end Prolog.Runtime;
