--  The lexical rules shared by the reader and the writer: character
--  classes, when an atom must be quoted, and how it is quoted.
--
--  SPARK: proved free of run-time errors. Needs_Quotes is proved against
--  a declarative statement of the rule, and Quote is proved to produce a
--  quoted atom that contains no raw control characters.
package Prolog.Lexical with Pure, SPARK_Mode is

   function Is_Symbol (C : Character) return Boolean is
     (C in '+' | '-' | '*' | '/' | '\' | '^' | '<' | '>' | '=' | '~' | ':'
         | '.' | '?' | '@' | '#' | '&' | '$');
   --  Symbol characters, which make up atoms such as =.. and :-.

   function Is_Alnum (C : Character) return Boolean is
     (C in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_'
      or else Character'Pos (C) >= 128);
   --  Bytes of UTF-8 sequences count as letters.

   function Is_Layout (C : Character) return Boolean is
     (C = ' ' or else Character'Pos (C) in 9 .. 13);

   function Starts_Letter_Atom (C : Character) return Boolean is
     (C in 'a' .. 'z' or else Character'Pos (C) >= 128);

   function Is_Solo_Atom (S : String) return Boolean is
     (S = "[]" or else S = "{}" or else S = "!" or else S = ";");

   function Is_Letter_Atom (S : String) return Boolean is
     (S'Length > 0 and then Starts_Letter_Atom (S (S'First))
      and then (for all C of S => Is_Alnum (C)));

   function Is_Symbol_Atom (S : String) return Boolean is
     (S'Length > 0 and then S /= "."
      and then (for all C of S => Is_Symbol (C)));

   function Needs_Quotes (S : String) return Boolean
     with Post => Needs_Quotes'Result
                  = not (Is_Solo_Atom (S) or else Is_Letter_Atom (S)
                         or else Is_Symbol_Atom (S));
   --  Whether writeq must quote the atom S to read it back.

   function Escape_Length (C : Character) return Positive is
     (case C is
         when ''' | '\' | ASCII.LF | ASCII.HT | ASCII.CR => 2,
         when ASCII.NUL .. ASCII.BS | ASCII.VT | ASCII.FF
            | ASCII.SO .. ASCII.US | ASCII.DEL =>
           (if Character'Pos (C) >= 16 then 5 else 4),
         when others => 1)
     with Post => Escape_Length'Result in 1 .. 5;
   --  The length of C inside a quoted atom: \' \\ \n \t \r, \xH\ or \xHH\
   --  for other control characters, or C itself.

   function Is_Control (C : Character) return Boolean is
     (Character'Pos (C) < 32 or else Character'Pos (C) = 127);

   Max_Quoted : constant := 100_000_000;

   function Quote (S : String) return String
     with Pre  => S'Length <= Max_Quoted,
          Post => Quote'Result'First = 1
                  and then Quote'Result'Length >= S'Length + 2
                  and then Quote'Result (1) = '''
                  and then Quote'Result (Quote'Result'Last) = '''
                  and then (for all C of Quote'Result => not Is_Control (C));
   --  S between single quotes, escaped so that it reads back as S.

   function Var_Name (N : Long_Long_Integer) return String
     with Pre  => N >= 0,
          Post => Var_Name'Result'Length >= 1
                  and then Var_Name'Result (Var_Name'Result'First)
                           in 'A' .. 'Z';
   --  The name writeq gives '$VAR'(N): A .. Z, then A1 .. Z1, A2, ...

end Prolog.Lexical;
