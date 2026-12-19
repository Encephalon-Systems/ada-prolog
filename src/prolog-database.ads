with Ada.Containers.Vectors;
with Prolog.Atoms; use Prolog.Atoms;
with Prolog.Terms; use Prolog.Terms;

--  Predicates and their clauses.
--
--  Clauses follow the logical update view: each has a birth and death
--  generation, and a call only sees the clauses alive when it started,
--  however the predicate changes while it runs.
package Prolog.Database is

   type Clause_Code is access function
     (Goal : Cell; Index : Positive; Body_T : out Cell) return Boolean;
   --  Compiled code for clause Index of a predicate: unify the head with
   --  Goal and, on success, build the body (true for a fact).

   type Clause_Rec is record
      Term : Stored;           --  always Head :- Body
      Key  : Cell;             --  first-argument key; Ref matches anything
      Born : Natural := 0;
      Died : Natural := Natural'Last;
      Code : Clause_Code := null;   --  null: interpret Term
      Code_Index : Natural := 0;
   end record;
   type Clause_Access is access Clause_Rec;

   package Clause_Vectors is new Ada.Containers.Vectors
     (Positive, Clause_Access);

   type Pred_Rec is record
      Name      : Atom_Id;
      Arity     : Natural;
      Clauses   : Clause_Vectors.Vector;
      Dynamic   : Boolean := False;
      Multifile : Boolean := False;
      Library   : Boolean := False;   --  from the prelude; user may replace
      File      : Atom_Id := 0;       --  file that defined it
      Load_Mark : Natural := 0;       --  consult run that last touched it
      Discontiguous : Boolean := False;
      Warned    : Boolean := False;   --  discontiguity already reported
   end record;
   type Pred_Access is access Pred_Rec;

   function Find (Name : Atom_Id; Arity : Natural) return Pred_Access;
   --  null if the predicate has never been mentioned.

   function Get (Name : Atom_Id; Arity : Natural) return Pred_Access;
   --  Creates an empty predicate if needed.

   function Generation return Natural;

   function Key_Of (First_Arg : Cell) return Cell;
   --  The indexing key of a (dereferenced) first argument.

   function Matches (C : Clause_Access; Key : Cell; Gen : Natural)
     return Boolean;
   --  Alive at Gen and compatible with Key.

   function Next_Match (P : Pred_Access; From : Positive; Key : Cell;
                        Gen : Natural) return Natural;
   --  The first matching clause index at or after From, or 0.

   procedure Add_Clause (P : Pred_Access; Head, Body_T : Cell;
                         At_End : Boolean := True;
                         Code : Clause_Code := null;
                         Code_Index : Natural := 0);

   procedure Erase (C : Clause_Access);
   --  Retract: the clause dies at the current generation.

   procedure Clear (P : Pred_Access);
   --  Erase every clause (for redefinition on consult).

   function Has_Clauses (P : Pred_Access) return Boolean;
   --  Any clause alive now.

   type Pred_Array is array (Positive range <>) of Pred_Access;
   function All_Preds return Pred_Array;

end Prolog.Database;
