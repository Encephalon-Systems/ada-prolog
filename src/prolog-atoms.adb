with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Containers.Indefinite_Vectors;
with Ada.Strings.Hash;

package body Prolog.Atoms is

   package Name_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (Key_Type        => String,
      Element_Type    => Atom_Id,
      Hash            => Ada.Strings.Hash,
      Equivalent_Keys => "=");

   package Name_Vectors is new Ada.Containers.Indefinite_Vectors
     (Index_Type => Natural, Element_Type => String);

   Table : Name_Maps.Map;
   Names : Name_Vectors.Vector;

   function Intern (Name : String) return Atom_Id is
      Pos : constant Name_Maps.Cursor := Table.Find (Name);
   begin
      if Name_Maps.Has_Element (Pos) then
         return Name_Maps.Element (Pos);
      end if;
      declare
         Id : constant Atom_Id := Atom_Id (Names.Length);
      begin
         Names.Append (Name);
         Table.Insert (Name, Id);
         return Id;
      end;
   end Intern;

   function Name (A : Atom_Id) return String is
   begin
      return Names.Element (Natural (A));
   end Name;

   function Count return Natural is (Natural (Names.Length));

end Prolog.Atoms;
