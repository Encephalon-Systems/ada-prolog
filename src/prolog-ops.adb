with Prolog.Errors;

package body Prolog.Ops is

   Current : T.Op_Table := T.Empty;

   --  A cache in front of the proved table, which is searched linearly: the
   --  reader asks about nearly every atom it reads, and most are not
   --  operators. Direct-mapped by atom id; Define empties it.
   type Defs is array (Op_Class) of Op_Def;
   type Slot is record
      Name  : Atom_Id := 0;
      Valid : Boolean := False;
      Found : Defs;
   end record;
   Slots : constant := 4096;
   Cache : array (0 .. Slots - 1) of Slot;

   function Cached (Name : Atom_Id) return Defs is
      S : Slot renames Cache (Natural (Name) mod Slots);
   begin
      if not (S.Valid and then S.Name = Name) then
         S := (Name => Name, Valid => True,
               Found => [for C in Op_Class => T.Lookup (Current, Name, C)]);
      end if;
      return S.Found;
   end Cached;

   function Lookup (Name : Atom_Id; Class : Op_Class) return Op_Def is
     (Cached (Name) (Class));

   procedure Define (Name : Atom_Id; Priority : Natural; Kind : Op_Type) is
   begin
      if Priority > 0 and then not T.Has_Room (Current, Name, Kind) then
         Prolog.Errors.Resource_Error ("operators");
      end if;
      T.Define (Current, Name, Priority, Kind);
      for S of Cache loop
         S.Valid := False;
      end loop;
   end Define;

   function Is_Op (Name : Atom_Id) return Boolean is
     (for some D of Cached (Name) => D.Priority > 0);

   function All_Ops return Op_List is (T.All_Ops (Current));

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
