with Ada.Containers.Hashed_Maps;

package body Prolog.Ops is

   type Key is record
      Name  : Atom_Id;
      Class : Op_Class;
   end record;

   function Hash (K : Key) return Ada.Containers.Hash_Type is
     (Ada.Containers.Hash_Type'Mod
        (Natural (K.Name) * 3 + Op_Class'Pos (K.Class)));

   package Op_Maps is new Ada.Containers.Hashed_Maps
     (Key, Op_Def, Hash, "=");

   Table : Op_Maps.Map;

   function Lookup (Name : Atom_Id; Class : Op_Class) return Op_Def is
      Pos : constant Op_Maps.Cursor := Table.Find ((Name, Class));
   begin
      if Op_Maps.Has_Element (Pos) then
         return Op_Maps.Element (Pos);
      end if;
      return (Priority => 0, Kind => XFX);
   end Lookup;

   procedure Define (Name : Atom_Id; Priority : Natural; Kind : Op_Type) is
      K : constant Key := (Name, Class_Of (Kind));
   begin
      if Priority = 0 then
         if Table.Contains (K) then
            Table.Delete (K);
         end if;
      else
         Table.Include (K, (Priority, Kind));
      end if;
   end Define;

   function Is_Op (Name : Atom_Id) return Boolean is
     (Table.Contains ((Name, Prefix)) or else Table.Contains ((Name, Infix))
      or else Table.Contains ((Name, Postfix)));

   function All_Ops return Op_List is
      Result : Op_List (1 .. Natural (Table.Length));
      I      : Natural := 0;
   begin
      for C in Table.Iterate loop
         I := I + 1;
         Result (I) :=
           (Op_Maps.Key (C).Name, Op_Maps.Element (C).Priority,
            Op_Maps.Element (C).Kind);
      end loop;
      return Result;
   end All_Ops;

   procedure D (Name : String; Priority : Natural; Kind : Op_Type) is
   begin
      Define (Intern (Name), Priority, Kind);
   end D;

begin
   --  The ISO table as Scryer has it, plus *->, =@= and \=@= for the prelude.
   D (":-", 1200, XFX);
   D ("-->", 1200, XFX);
   D (":-", 1200, FX);
   D ("?-", 1200, FX);
   D (";", 1100, XFY);
   D ("|", 1100, XFY);
   D ("->", 1050, XFY);
   D ("*->", 1050, XFY);
   D (",", 1000, XFY);
   D ("\+", 900, FY);
   D ("=", 700, XFX);
   D ("\=", 700, XFX);
   D ("==", 700, XFX);
   D ("\==", 700, XFX);
   D ("@<", 700, XFX);
   D ("@>", 700, XFX);
   D ("@=<", 700, XFX);
   D ("@>=", 700, XFX);
   D ("=..", 700, XFX);
   D ("=@=", 700, XFX);
   D ("\=@=", 700, XFX);
   D ("is", 700, XFX);
   D ("=:=", 700, XFX);
   D ("=\=", 700, XFX);
   D ("<", 700, XFX);
   D (">", 700, XFX);
   D ("=<", 700, XFX);
   D (">=", 700, XFX);
   D (":", 600, XFY);
   D ("+", 500, YFX);
   D ("-", 500, YFX);
   D ("/\", 500, YFX);
   D ("\/", 500, YFX);
   D ("xor", 500, YFX);
   D ("*", 400, YFX);
   D ("/", 400, YFX);
   D ("//", 400, YFX);
   D ("rem", 400, YFX);
   D ("mod", 400, YFX);
   D ("div", 400, YFX);
   D ("<<", 400, YFX);
   D (">>", 400, YFX);
   D ("**", 200, XFX);
   D ("^", 200, XFY);
   D ("-", 200, FY);
   D ("+", 200, FY);
   D ("\", 200, FY);
end Prolog.Ops;
