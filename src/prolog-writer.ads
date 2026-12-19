with Prolog.Terms; use Prolog.Terms;

--  Term output. The layout follows Scryer Prolog's, so the two systems'
--  outputs can be compared byte for byte.
package Prolog.Writer is

   type Options is record
      Quoted      : Boolean := False;
      Ignore_Ops  : Boolean := False;
      Number_Vars : Boolean := True;
   end record;

   function Image (T : Cell; Opt : Options := (others => <>)) return String;

   function Float_Image (F : Long_Float) return String;
   --  Shortest text that reads back as F.

   function Atom_Image (Name : String; Quoted : Boolean) return String;

end Prolog.Writer;
