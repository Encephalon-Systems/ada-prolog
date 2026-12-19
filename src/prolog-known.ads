with Prolog.Atoms; use Prolog.Atoms;
pragma Elaborate_All (Prolog.Atoms);

--  Atoms the system refers to by name.
package Prolog.Known is

   Nil          : constant Atom_Id := Intern ("[]");
   Dot          : constant Atom_Id := Intern ("[|]");  --  the list constructor, as in Scryer
   Curly        : constant Atom_Id := Intern ("{}");
   Comma        : constant Atom_Id := Intern (",");
   Semicolon    : constant Atom_Id := Intern (";");
   Bar          : constant Atom_Id := Intern ("|");
   Arrow        : constant Atom_Id := Intern ("->");
   Soft_Arrow   : constant Atom_Id := Intern ("*->");
   Neck         : constant Atom_Id := Intern (":-");
   Query        : constant Atom_Id := Intern ("?-");
   Not_Provable : constant Atom_Id := Intern ("\+");
   Cut          : constant Atom_Id := Intern ("!");
   True_A       : constant Atom_Id := Intern ("true");
   False_A      : constant Atom_Id := Intern ("false");
   Fail         : constant Atom_Id := Intern ("fail");
   Call         : constant Atom_Id := Intern ("call");
   Catch        : constant Atom_Id := Intern ("catch");
   Throw        : constant Atom_Id := Intern ("throw");
   Findall      : constant Atom_Id := Intern ("findall");
   Minus        : constant Atom_Id := Intern ("-");
   Plus         : constant Atom_Id := Intern ("+");
   Slash        : constant Atom_Id := Intern ("/");
   Colon        : constant Atom_Id := Intern (":");
   Equals       : constant Atom_Id := Intern ("=");
   End_Of_File  : constant Atom_Id := Intern ("end_of_file");
   Error        : constant Atom_Id := Intern ("error");
   Empty        : constant Atom_Id := Intern ("");
   On           : constant Atom_Id := Intern ("on");
   Off          : constant Atom_Id := Intern ("off");
   Codes        : constant Atom_Id := Intern ("codes");
   Chars        : constant Atom_Id := Intern ("chars");
   Atom_A       : constant Atom_Id := Intern ("atom");
   Library      : constant Atom_Id := Intern ("library");
   Exceeded     : constant Atom_Id := Intern ("inference_limit_exceeded");
end Prolog.Known;
