with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Prolog.Atoms;          use Prolog.Atoms;
with Prolog.Terms;          use Prolog.Terms;

--  Reads Prolog terms from text: a tokenizer and an operator-precedence
--  parser driven by Prolog.Ops.
package Prolog.Reader is

   type Source is record
      Text : Unbounded_String;
      Name : Unbounded_String;   --  file name, for messages
      Pos  : Positive := 1;
      Line : Positive := 1;
   end record;

   procedure Open (S : out Source; Text : String; Name : String := "");

   type Var_Entry is record
      Name  : Atom_Id;
      Value : Cell;
      Uses  : Natural;
   end record;
   type Var_List is array (Positive range <>) of Var_Entry;
   type Var_List_Access is access Var_List;

   type Read_Result is record
      Term     : Cell;
      At_End   : Boolean := False;       --  no term before end of input
      Vars     : Var_List_Access := null;
      Line     : Positive := 1;          --  where the term started
   end record;

   function Read (S : in out Source) return Read_Result;
   --  The next clause or query, ending in "." followed by layout.
   --  Raises Syntax_Error with a message after skipping past the bad term.

   function Parse_Text (Text : String) return Cell;
   --  One term from Text, with or without the final ".".

   type Quote_Mode is (As_Codes, As_Chars, As_Atom);
   Double_Quotes : Quote_Mode := As_Chars;   --  as in Scryer
   Back_Quotes   : Quote_Mode := As_Codes;

   function Last_Error return String;

end Prolog.Reader;
