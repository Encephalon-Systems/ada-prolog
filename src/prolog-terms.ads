with Prolog.Atoms; use Prolog.Atoms;

--  Terms live on a single global heap of tagged cells, WAM style.
--
--  A term VALUE is a Cell. Atoms, integers and floats are immediate; a
--  variable is a Ref to a heap address; a compound is a Str pointing at a
--  Fun cell (name and arity) that is followed by its arguments. An unbound
--  variable is a heap cell that refers to itself.
--
--  Every change to a heap cell is recorded on the trail with the old cell,
--  so backtracking restores bindings by undoing the trail to a mark and
--  discards newer cells by lowering the heap top.
package Prolog.Terms is

   subtype Index is Natural;   --  heap address; 0 means none

   type Tag is (Ref, Atm, Int, Flt, Str, Fun, Slot);

   type Cell (T : Tag := Ref) is record
      case T is
         when Ref  => Addr    : Index := 0;
         when Atm  => Atom    : Atom_Id := 0;
         when Int  => Ival    : Long_Long_Integer := 0;
         when Flt  => Fval    : Long_Float := 0.0;
         when Str  => Fun_At  : Index := 0;
         when Fun  => Name    : Atom_Id := 0;
                      Arity   : Natural := 0;
         when Slot => Slot_No : Positive := 1;   --  only in stored terms
      end case;
   end record;

   type Cell_Array is array (Positive range <>) of Cell;
   type Cell_Array_Access is access Cell_Array;

   --  Construction ---------------------------------------------------

   function Mk_Atom (A : Atom_Id) return Cell is ((T => Atm, Atom => A));
   function Mk_Int (I : Long_Long_Integer) return Cell is
     ((T => Int, Ival => I));
   function Mk_Float (F : Long_Float) return Cell is ((T => Flt, Fval => F));

   function New_Var return Cell;
   --  A fresh unbound variable.

   function New_Struct (Name : Atom_Id; Arity : Positive) return Cell;
   --  A compound whose arguments are fresh variables; fill them with
   --  Set_Arg before the structure becomes visible to other code.

   procedure Set_Arg (S : Cell; I : Positive; V : Cell);
   function Mk_Struct (Name : Atom_Id; Args : Cell_Array) return Cell;
   function Mk_List (Items : Cell_Array; Tail : Cell) return Cell;
   function Mk_Pair (Name : Atom_Id; A, B : Cell) return Cell;

   --  Inspection -----------------------------------------------------

   function Deref (C : Cell) return Cell;
   function Is_Var (C : Cell) return Boolean is (C.T = Ref);
   --  Only meaningful on a dereferenced cell.

   function Functor (S : Cell) return Atom_Id;   --  S is a Str
   function Arity (S : Cell) return Natural;     --  S is a Str
   function Arg (S : Cell; I : Positive) return Cell;  --  not dereferenced

   function Is_Atom (C : Cell; A : Atom_Id) return Boolean;
   function Is_Struct (C : Cell; Name : Atom_Id; N : Natural) return Boolean;
   --  On a dereferenced cell.

   function Is_Callable (C : Cell) return Boolean is (C.T in Atm | Str);
   function Is_Number (C : Cell) return Boolean is (C.T in Int | Flt);
   function Is_Atomic (C : Cell) return Boolean is (C.T in Atm | Int | Flt);

   function Name_Of (C : Cell) return Atom_Id;
   --  Functor name of an atom or compound.
   function Arity_Of (C : Cell) return Natural;
   --  0 for an atom.

   --  Lists ----------------------------------------------------------

   type List_State is (Proper, Partial, Not_List);
   --  Partial: ends in an unbound variable.

   function List_Kind (L : Cell) return List_State;
   function List_Length (L : Cell) return Natural;  --  of a proper prefix
   function List_Items (L : Cell) return Cell_Array;
   --  The elements of a proper list (dereferenced).

   --  Binding and backtracking --------------------------------------

   procedure Bind (Var : Cell; Value : Cell);
   --  Var is an unbound dereferenced Ref.

   procedure Set_Cell (Addr : Index; Value : Cell);
   --  Overwrite a heap cell, trailing the old value. Used for global
   --  mutable flags that must revert on backtracking.
   function Get_Cell (Addr : Index) return Cell;

   function Unify (A, B : Cell) return Boolean;
   --  On failure the caller backtracks; partial bindings are on the trail.

   function Heap_Top return Index;
   function Trail_Top return Natural;
   procedure Undo_To (Mark : Natural);
   procedure Reset_Heap (To : Index);
   --  Discard heap cells above To. Only valid after undoing the trail
   --  to a mark taken when the heap had at most To cells.

   --  Standard order -------------------------------------------------

   function Compare (A, B : Cell) return Integer;
   --  -1, 0 or 1 under the standard order of terms.

   function Variant_Equal (A, B : Cell) return Boolean;
   --  ==/2: identical terms.

   function Is_Ground (C : Cell) return Boolean;

   --  Stored terms ---------------------------------------------------
   --
   --  A term copied off the heap, so it survives backtracking: clauses,
   --  findall results and exception balls. Variables become Slot cells
   --  numbered from 1; Str cells point into Code.

   type Stored is record
      Code : Cell_Array_Access := null;
      Root : Cell;
      Vars : Natural := 0;
   end record;

   function Store (T : Cell) return Stored;
   function Load (S : Stored) return Cell;
   --  A fresh copy on the heap with new variables.

   function Load_With (S : Stored; Base : Index) return Cell;
   --  Load whose variables are the cells Base + 1 .. Base + S.Vars,
   --  which the caller has already allocated (see New_Vars).
   function New_Vars (N : Natural) return Index;
   --  Allocate N fresh variables; returns the address before the first.

   function Copy (T : Cell) return Cell;
   --  copy_term/2.

   procedure Free (S : in out Stored);

   --  Garbage collection ----------------------------------------------
   --
   --  Mark and slide, over the cells above a FLOOR only. Ada code outside
   --  the run that collects (a built-in that called the solver, the
   --  toplevel) may hold cells below the floor in its own variables, so
   --  those never move. Sliding keeps the order of the survivors, so a
   --  heap top saved by a choicepoint still separates older cells from
   --  newer ones: Forward_Mark gives its new value.
   --
   --  Every write to an existing cell is trailed, so an older cell that
   --  points above the floor is found through the trail, without scanning
   --  the cells below it.
   --
   --  Protocol (Prolog.Engine.Collect):
   --    Begin_Collect (Floor, Trail_Floor);
   --    Kill_Trail (I) for each entry no choicepoint can undo;
   --    Mark_Trail;  Mark every other root;  Compact;
   --    replace every root R by Forward (R) (cells), Forward_Addr (A)
   --    (addresses of cells), Forward_Mark (H) (saved heap tops),
   --    Forward_Trail_Mark (T) (saved trail tops);
   --    End_Collect.

   procedure Begin_Collect (Floor : Index; Trail_Floor : Natural);
   --  Trail entries above Trail_Floor may be dropped (Kill_Trail) and are
   --  compacted; the ones below are left exactly where they are.
   procedure Kill_Trail (I : Positive);
   --  Entry I can no longer be undone by any choicepoint: drop it.
   function Trail_Entry_Addr (I : Positive) return Index;
   procedure Mark_Trail;
   --  Mark what the remaining trail entries refer to. After Kill_Trail.
   procedure Mark (C : Cell);
   procedure Mark_Addr (A : Index);
   procedure Compact;
   function Forward (C : Cell) return Cell;
   function Forward_Addr (A : Index) return Index;
   function Forward_Mark (H : Index) return Index;
   function Forward_Trail_Mark (T : Natural) return Natural;
   procedure End_Collect;

   function Low_Water return Index;
   procedure Set_Low_Water (H : Index);
   --  The lowest heap top since Set_Low_Water: Reset_Heap lowers it. A
   --  run's floor is the lower of its starting top and this.
   function Trail_Low_Water return Natural;
   procedure Set_Trail_Low_Water (T : Natural);
   --  The same for the trail: Undo_To lowers it.

   GC_Threshold : Natural := 4_000_000;
   --  Collect when this many cells lie above the floor. Raised after a
   --  collection that keeps much, so a large live heap does not thrash.

   type GC_Stats is record
      Collections : Natural := 0;
      Reclaimed   : Long_Long_Integer := 0;   --  cells
   end record;
   function Statistics return GC_Stats;

   Heap_Overflow : exception;
   Max_Heap : constant := 64_000_000;   --  cells

end Prolog.Terms;
