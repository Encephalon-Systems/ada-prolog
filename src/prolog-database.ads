with Ada.Containers;
with Ada.Containers.Hashed_Maps;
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

   --  First-argument index over Back. A clause keeps its position for life
   --  and Back only grows, so each list stays in ascending order.
   type Key_Kind is (K_Atom, K_Int, K_Fun);
   type Index_Key is record
      Kind  : Key_Kind;
      Value : Long_Long_Integer;   --  atom id, integer, or functor name
      Arity : Natural := 0;
   end record;
   --  Modular arithmetic: any 64-bit integer is a key.
   use type Ada.Containers.Hash_Type;
   function Key_Hash (K : Index_Key) return Ada.Containers.Hash_Type is
     (Ada.Containers.Hash_Type'Mod (K.Value) * 31
      + Ada.Containers.Hash_Type'Mod (K.Arity) * 7
      + Ada.Containers.Hash_Type'Mod (Key_Kind'Pos (K.Kind)));
   package Pos_Vectors is new Ada.Containers.Vectors (Positive, Positive);
   package Key_Maps is new Ada.Containers.Hashed_Maps
     (Index_Key, Pos_Vectors.Vector, Key_Hash, "=", Pos_Vectors."=");

   type Pred_Rec is record
      Name      : Atom_Id;
      Arity     : Natural;
      Front     : Clause_Vectors.Vector;   --  asserta'd, newest last
      Back      : Clause_Vectors.Vector;   --  consulted and assertz'd
      Dynamic   : Boolean := False;
      Multifile : Boolean := False;
      Library   : Boolean := False;   --  from the prelude; user may replace
      File      : Atom_Id := 0;       --  file that defined it
      Load_Mark : Natural := 0;       --  consult run that last touched it
      Discontiguous : Boolean := False;
      Warned    : Boolean := False;   --  discontiguity already reported
      Keyed     : Key_Maps.Map;
      --  Back positions of clauses whose first argument is an atom, an
      --  integer or a compound, by that key.
      Unkeyed   : Pos_Vectors.Vector;
      --  Back positions of the rest (a variable or a float there): they
      --  are candidates for every call.
      Defined   : Boolean := False;
      --  Has had a clause since it was created or last abolished. Its
      --  clauses may all be retracted; it still exists.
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

   --  Clause positions. A clause keeps its position for life, so a
   --  choicepoint can hold one while asserta/1 adds clauses in front:
   --  Back (I) is at position I and Front (I) at position -I, and the
   --  order is -Front'Length .. -1, then 1 .. Back'Length. 0 means none.
   subtype Clause_Pos is Integer;

   function First (P : Pred_Access) return Clause_Pos;
   function Next (P : Pred_Access; Pos : Clause_Pos) return Clause_Pos;
   function Clause_At (P : Pred_Access; Pos : Clause_Pos) return Clause_Access
     with Pre => Pos /= 0;

   function Next_Match (P : Pred_Access; From : Clause_Pos; Key : Cell;
                        Gen : Natural) return Clause_Pos;
   --  The first matching clause at or after From (0: none), or 0.

   function Is_Empty (P : Pred_Access) return Boolean;
   --  No clauses, alive or dead.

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
