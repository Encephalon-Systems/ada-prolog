with Prolog.Atoms; use Prolog.Atoms;

--  Operator tables as values: what op/3 changes and the reader and writer
--  consult. Prolog.Ops keeps the current table.
--
--  SPARK: proved free of run-time errors, with a complete functional
--  contract for Define. After Define the changed operator has exactly its
--  new definition and every other (name, class) pair looks up as before;
--  keys stay unique, so a removed operator is really gone.
package Prolog.Op_Tables with SPARK_Mode is

   --  The contracts are for the provers; checked at run time the frame
   --  conditions would scan the whole table on every change.
   pragma Assertion_Policy (Ignore);

   type Op_Type is (XFX, XFY, YFX, FY, FX, XF, YF);
   subtype Infix_Type is Op_Type range XFX .. YFX;
   subtype Prefix_Type is Op_Type range FY .. FX;
   subtype Postfix_Type is Op_Type range XF .. YF;

   type Op_Class is (Prefix, Infix, Postfix);

   function Class_Of (Kind : Op_Type) return Op_Class is
     (case Kind is
         when Infix_Type => Infix,
         when Prefix_Type => Prefix,
         when Postfix_Type => Postfix);

   subtype Priority_Type is Natural range 0 .. 1200;

   type Op_Def is record
      Priority : Priority_Type := 0;   --  0: not an operator of this class
      Kind     : Op_Type := XFX;
   end record;

   No_Op : constant Op_Def := (Priority => 0, Kind => XFX);

   Capacity : constant := 1024;

   type Op_Table is private;

   function Valid (T : Op_Table) return Boolean;
   --  The representation invariant: one entry per (name, class), every
   --  entry a real operator whose kind belongs to its class.

   function Empty return Op_Table
     with Post => Valid (Empty'Result) and then Size (Empty'Result) = 0;

   function Size (T : Op_Table) return Natural
     with Post => Size'Result <= Capacity;
   --  How many (name, class) pairs are operators.

   function Lookup (T : Op_Table; Name : Atom_Id; Class : Op_Class)
     return Op_Def
     with Pre  => Valid (T),
          Post => (if Lookup'Result.Priority > 0
                   then Class_Of (Lookup'Result.Kind) = Class
                   else Lookup'Result = No_Op);

   function Is_Op (T : Op_Table; Name : Atom_Id) return Boolean is
     (for some C in Op_Class => Lookup (T, Name, C).Priority > 0)
     with Pre => Valid (T);

   function Has_Room (T : Op_Table; Name : Atom_Id; Kind : Op_Type)
     return Boolean is
     (Size (T) < Capacity
      or else Lookup (T, Name, Class_Of (Kind)).Priority > 0)
     with Pre => Valid (T);
   --  Define with a nonzero priority needs a free entry unless it only
   --  changes an existing operator.

   procedure Define
     (T        : in out Op_Table;
      Name     : Atom_Id;
      Priority : Priority_Type;
      Kind     : Op_Type)
     with Pre  => Valid (T)
                  and then (Priority = 0 or else Has_Room (T, Name, Kind)),
          Post => Valid (T)
                  and then Lookup (T, Name, Class_Of (Kind))
                           = (if Priority = 0 then No_Op
                              else (Priority, Kind))
                  and then
                  (for all N in Atom_Id =>
                     (for all C in Op_Class =>
                        (if N /= Name or else C /= Class_Of (Kind)
                         then Lookup (T, N, C) = Lookup (T'Old, N, C))));
   --  op (Priority, Kind, Name). Priority 0 removes the operator.

   type Op_Entry is record
      Name     : Atom_Id := 0;
      Priority : Priority_Type := 0;
      Kind     : Op_Type := XFX;
   end record;
   type Op_List is array (Positive range <>) of Op_Entry;

   function All_Ops (T : Op_Table) return Op_List
     with Pre  => Valid (T),
          Post => All_Ops'Result'First = 1
                  and then All_Ops'Result'Length = Size (T)
                  and then
                  (for all E of All_Ops'Result =>
                     E.Priority > 0
                     and then Lookup (T, E.Name, Class_Of (E.Kind))
                              = (E.Priority, E.Kind));
   --  Every operator, for current_op/3.

private

   type Slot is record
      Name  : Atom_Id := 0;
      Class : Op_Class := Prefix;
      Def   : Op_Def := No_Op;
   end record;

   type Slot_Array is array (1 .. Capacity) of Slot;

   type Op_Table is record
      Slots : Slot_Array;
      Last  : Natural range 0 .. Capacity := 0;
   end record;

   function Size (T : Op_Table) return Natural is (T.Last);

   function Valid (T : Op_Table) return Boolean is
     ((for all I in 1 .. T.Last =>
         T.Slots (I).Def.Priority > 0
         and then Class_Of (T.Slots (I).Def.Kind) = T.Slots (I).Class)
      and then
      (for all I in 1 .. T.Last =>
         (for all J in 1 .. T.Last =>
            (if I /= J then T.Slots (I).Name /= T.Slots (J).Name
                            or else T.Slots (I).Class /= T.Slots (J).Class))));

   function Empty return Op_Table is ((Slots => <>, Last => 0));

   function Matches (S : Slot; Name : Atom_Id; Class : Op_Class)
     return Boolean is (S.Name = Name and then S.Class = Class);

   function Find (T : Op_Table; Name : Atom_Id; Class : Op_Class)
     return Natural
     with Post => Find'Result <= T.Last
                  and then (if Find'Result > 0
                            then Matches (T.Slots (Find'Result), Name, Class)
                            else (for all I in 1 .. T.Last =>
                                    not Matches (T.Slots (I), Name, Class)));
   --  The slot holding (Name, Class), or 0. Valid makes it the only one.

   function Lookup (T : Op_Table; Name : Atom_Id; Class : Op_Class)
     return Op_Def is
     (if Find (T, Name, Class) > 0
      then T.Slots (Find (T, Name, Class)).Def else No_Op);

end Prolog.Op_Tables;
