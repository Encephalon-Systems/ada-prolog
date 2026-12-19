with Prolog.Atom_Tables;

package body Prolog.Atoms is

   package Tables renames Prolog.Atom_Tables;

   --  The one atom table. Its arrays are large but mostly untouched, so
   --  they cost address space, not memory.
   Store : Tables.Atom_Table;

   function Intern (Name : String) return Atom_Id is
      Id : Tables.Atom_Index;
   begin
      Tables.Intern (Store, Name, Id);
      if Id = 0 then
         raise Storage_Error with "atom table full";
      end if;
      return Atom_Id (Id - 1);
   end Intern;

   function Name (A : Atom_Id) return String is
      Raw : constant String := Tables.Name (Store, Positive (A + 1));
   begin
      --  Callers index names from 1.
      return Result : constant String (1 .. Raw'Length) := Raw;
   end Name;

   function Count return Natural is (Tables.Count (Store));

end Prolog.Atoms;
