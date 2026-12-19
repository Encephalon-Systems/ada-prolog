with Prolog.Atoms; use Prolog.Atoms;
with Prolog.Op_Tables;

--  The current operator table, as changed by op/3. The table itself and
--  its proofs are in Prolog.Op_Tables; this package keeps the one in use.
package Prolog.Ops is

   package T renames Prolog.Op_Tables;

   subtype Op_Type is T.Op_Type;
   function XFX return Op_Type renames T.XFX;
   function XFY return Op_Type renames T.XFY;
   function YFX return Op_Type renames T.YFX;
   function FY return Op_Type renames T.FY;
   function FX return Op_Type renames T.FX;
   function XF return Op_Type renames T.XF;
   function YF return Op_Type renames T.YF;

   subtype Op_Class is T.Op_Class;
   function Prefix return Op_Class renames T.Prefix;
   function Infix return Op_Class renames T.Infix;
   function Postfix return Op_Class renames T.Postfix;

   subtype Op_Def is T.Op_Def;
   subtype Op_Entry is T.Op_Entry;
   subtype Op_List is T.Op_List;

   function Class_Of (Kind : Op_Type) return Op_Class renames T.Class_Of;

   function Lookup (Name : Atom_Id; Class : Op_Class) return Op_Def;

   procedure Define (Name : Atom_Id; Priority : Natural; Kind : Op_Type)
     with Pre => Priority <= 1200;
   --  Priority 0 removes the definition. Raises resource_error when the
   --  table is full.

   function Is_Op (Name : Atom_Id) return Boolean;
   --  An operator of any class.

   function All_Ops return Op_List;

end Prolog.Ops;
