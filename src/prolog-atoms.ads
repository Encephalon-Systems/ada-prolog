--  The atom table. Every atom is interned once; atoms compare by identity.
package Prolog.Atoms is
   pragma Elaborate_Body;

   type Atom_Id is new Natural;

   function Intern (Name : String) return Atom_Id;
   --  The atom named Name, created on first use. Names are UTF-8 bytes.

   function Name (A : Atom_Id) return String;

   function Count return Natural;
   --  How many atoms exist.

end Prolog.Atoms;
