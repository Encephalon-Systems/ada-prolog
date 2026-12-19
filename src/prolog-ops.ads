with Prolog.Atoms; use Prolog.Atoms;

--  The operator table, as changed by op/3.
package Prolog.Ops is

   type Op_Type is (XFX, XFY, YFX, FY, FX, XF, YF);
   subtype Infix_Type is Op_Type range XFX .. YFX;
   subtype Prefix_Type is Op_Type range FY .. FX;
   subtype Postfix_Type is Op_Type range XF .. YF;

   type Op_Class is (Prefix, Infix, Postfix);

   type Op_Def is record
      Priority : Natural := 0;     --  0: not an operator of this class
      Kind     : Op_Type := XFX;
   end record;

   function Lookup (Name : Atom_Id; Class : Op_Class) return Op_Def;

   procedure Define (Name : Atom_Id; Priority : Natural; Kind : Op_Type);
   --  Priority 0 removes the definition.

   function Class_Of (Kind : Op_Type) return Op_Class is
     (case Kind is
         when Infix_Type => Infix,
         when Prefix_Type => Prefix,
         when Postfix_Type => Postfix);

   function Is_Op (Name : Atom_Id) return Boolean;
   --  An operator of any class.

   type Op_Entry is record
      Name     : Atom_Id;
      Priority : Natural;
      Kind     : Op_Type;
   end record;
   type Op_List is array (Positive range <>) of Op_Entry;

   function All_Ops return Op_List;

end Prolog.Ops;
