with Ada.Containers.Vectors;
with Prolog.Known;
with Prolog.Lexical; use Prolog.Lexical;
with Prolog.Ops;  use Prolog.Ops;
use type Prolog.Ops.Op_Type;
with Prolog.Text;

package body Prolog.Reader is

   Error_Text : Unbounded_String;

   function Last_Error return String is (To_String (Error_Text));

   procedure Open (S : out Source; Text : String; Name : String := "") is
   begin
      S := (Text => To_Unbounded_String (Text),
            Name => To_Unbounded_String (Name),
            Pos  => 1,
            Line => 1);
   end Open;

   ---------------------------------------------------------------------
   --  Tokens
   ---------------------------------------------------------------------

   type Token_Kind is
     (T_Name, T_Var, T_Int, T_Float, T_String, T_Back,
      T_Open, T_Close, T_Open_List, T_Close_List, T_Open_Curly,
      T_Close_Curly, T_Comma, T_Bar, T_End, T_EOF);

   type Token is record
      Kind   : Token_Kind := T_EOF;
      Text   : Unbounded_String;
      Ival   : Long_Long_Integer := 0;
      Min_Magnitude : Boolean := False;
      --  The literal was 9223372036854775808: only its negation fits, so
      --  Ival holds Long_Long_Integer'First.
      Fval   : Long_Float := 0.0;
      Layout : Boolean := False;   --  layout text came before this token
      Quoted : Boolean := False;
      Line   : Positive := 1;
   end record;

   Bad : exception;

   procedure Fail (S : Source; Msg : String) is
   begin
      Error_Text := To_Unbounded_String
        ((if Length (S.Name) > 0 then To_String (S.Name) & ":" else "")
         & S.Line'Image (2 .. S.Line'Image'Last) & ": " & Msg);
      raise Bad;
   end Fail;

   function Peek_Char (S : Source; Ahead : Natural := 0) return Character is
     (if S.Pos + Ahead <= Length (S.Text)
      then Element (S.Text, S.Pos + Ahead) else ASCII.NUL);

   function At_EOF (S : Source; Ahead : Natural := 0) return Boolean is
     (S.Pos + Ahead > Length (S.Text));

   procedure Advance (S : in out Source; N : Positive := 1) is
   begin
      for I in 1 .. N loop
         if not At_EOF (S) and then Element (S.Text, S.Pos) = ASCII.LF then
            S.Line := S.Line + 1;
         end if;
         S.Pos := S.Pos + 1;
      end loop;
   end Advance;

   --  Skip layout and comments; True if anything was skipped.
   function Skip_Layout (S : in out Source) return Boolean is
      Skipped : Boolean := False;
   begin
      loop
         if At_EOF (S) then
            return Skipped;
         elsif Is_Layout (Peek_Char (S)) then
            Advance (S);
         elsif Peek_Char (S) = '%' then
            while not At_EOF (S) and then Peek_Char (S) /= ASCII.LF loop
               Advance (S);
            end loop;
         elsif Peek_Char (S) = '/' and then Peek_Char (S, 1) = '*' then
            Advance (S, 2);
            loop
               if At_EOF (S) then
                  Fail (S, "unterminated block comment");
               end if;
               exit when Peek_Char (S) = '*' and then Peek_Char (S, 1) = '/';
               Advance (S);
            end loop;
            Advance (S, 2);
         else
            return Skipped;
         end if;
         Skipped := True;
      end loop;
   end Skip_Layout;

   function Digit_Value (C : Character) return Natural is
     (case C is
         when '0' .. '9' => Character'Pos (C) - Character'Pos ('0'),
         when 'a' .. 'z' => Character'Pos (C) - Character'Pos ('a') + 10,
         when 'A' .. 'Z' => Character'Pos (C) - Character'Pos ('A') + 10,
         when others => 99);

   --  One character of a quoted item, after escapes; Q is the quote.
   --  Returns -1 for a line continuation (contributes nothing).
   function Quoted_Char (S : in out Source; Q : Character) return Integer is
      C : constant Character := Peek_Char (S);
   begin
      if At_EOF (S) then
         Fail (S, "unterminated quoted item");
      end if;
      if C = Q then
         --  Caller checked this is a doubled quote.
         Advance (S, 2);
         return Character'Pos (Q);
      elsif C /= '\' then
         --  Decode reads at most 4 bytes, so give it only those: copying
         --  the whole source here made every quoted item cost the length
         --  of the file (a 390,000-line file took over five minutes).
         declare
            P    : Positive := S.Pos;
            Code : Natural;
            Last : constant Natural :=
              Natural'Min (S.Pos + 3, Length (S.Text));
            Str  : constant String (S.Pos .. Last) :=
              Slice (S.Text, S.Pos, Last);
         begin
            Prolog.Text.Decode (Str, P, Code);
            Advance (S, P - S.Pos);
            return Code;
         end;
      end if;
      Advance (S);
      declare
         E : constant Character := Peek_Char (S);
      begin
         Advance (S);
         case E is
            when 'n' => return 10;
            when 't' => return 9;
            when 'r' => return 13;
            when 'a' => return 7;
            when 'b' => return 8;
            when 'f' => return 12;
            when 'v' => return 11;
            when 'e' => return 27;
            when 's' => return 32;
            when 'z' => return -1;
            when '0' .. '7' | 'x' =>
               declare
                  Base : constant Natural := (if E = 'x' then 16 else 8);
                  V    : Natural := (if E = 'x' then 0 else Digit_Value (E));
               begin
                  while Digit_Value (Peek_Char (S)) < Base loop
                     V := V * Base + Digit_Value (Peek_Char (S));
                     if V > Prolog.Text.Max_Code then
                        Fail (S, "character code out of range");
                     end if;
                     Advance (S);
                  end loop;
                  if Peek_Char (S) /= '\' then
                     Fail (S, "missing \ after numeric escape");
                  end if;
                  Advance (S);
                  return V;
               end;
            when '\' | ''' | '"' | '`' => return Character'Pos (E);
            when ASCII.LF => return -1;
            when others =>
               Fail (S, "undefined escape sequence \" & E);
               return 0;
         end case;
      end;
   end Quoted_Char;

   --  The codes of a quoted item; the opening quote is already consumed.
   function Quoted_Text (S : in out Source; Q : Character) return String is
      Result : Unbounded_String;
   begin
      loop
         if At_EOF (S) then
            Fail (S, "unterminated quoted item");
         end if;
         if Peek_Char (S) = Q then
            if Peek_Char (S, 1) = Q then
               Advance (S, 2);
               Append (Result, Q);
            else
               Advance (S);
               return To_String (Result);
            end if;
         else
            declare
               Code : constant Integer := Quoted_Char (S, Q);
            begin
               if Code >= 0 then
                  Append (Result, Prolog.Text.Encode (Code));
               end if;
            end;
         end if;
      end loop;
   end Quoted_Text;

   procedure Number_Token (S : in out Source; T : in out Token) is
      V : Long_Long_Long_Integer := 0;   --  wide enough for 2**63
      Limit : constant := 2 ** 63;

      procedure Digits_In (Base : Natural) is
         Any : Boolean := False;
      begin
         loop
            if Digit_Value (Peek_Char (S)) < Base then
               V := V * Long_Long_Long_Integer (Base)
                 + Long_Long_Long_Integer (Digit_Value (Peek_Char (S)));
               if V > Limit then
                  Fail (S, "integer too large (no bignums yet)");
               end if;
               Any := True;
               Advance (S);
            elsif Peek_Char (S) = '_' and then Any
              and then Digit_Value (Peek_Char (S, 1)) < Base
            then
               Advance (S);
            else
               exit;
            end if;
         end loop;
         if not Any then
            Fail (S, "digits expected");
         end if;
      end Digits_In;

      procedure Set_Int is
      begin
         T.Min_Magnitude := V = Limit;
         T.Ival := (if V = Limit then Long_Long_Integer'First
                    else Long_Long_Integer (V));
      end Set_Int;
   begin
      T.Kind := T_Int;
      T.Min_Magnitude := False;
      if Peek_Char (S) = '0' and then Peek_Char (S, 1) = ''' then
         --  0'c: a character code.
         Advance (S, 2);
         if Peek_Char (S) = ''' and then Peek_Char (S, 1) = ''' then
            Advance (S, 2);
            T.Ival := Character'Pos (''');
         else
            declare
               Code : constant Integer := Quoted_Char (S, ASCII.NUL);
            begin
               T.Ival := Long_Long_Integer (Integer'Max (Code, 0));
            end;
         end if;
         return;
      elsif Peek_Char (S) = '0' and then Peek_Char (S, 1) in 'x' | 'o' | 'b'
        and then Digit_Value (Peek_Char (S, 2)) <
          (case Peek_Char (S, 1) is when 'x' => 16, when 'o' => 8,
             when others => 2)
      then
         declare
            Base : constant Natural :=
              (case Peek_Char (S, 1) is when 'x' => 16, when 'o' => 8,
                 when others => 2);
         begin
            Advance (S, 2);
            Digits_In (Base);
            Set_Int;
            return;
         end;
      end if;
      declare
         Start : constant Positive := S.Pos;
      begin
         Digits_In (10);
         if Peek_Char (S) = '.' and then Peek_Char (S, 1) in '0' .. '9' then
            Advance (S);
            while Peek_Char (S) in '0' .. '9' loop
               Advance (S);
            end loop;
            if Peek_Char (S) in 'e' | 'E'
              and then (Peek_Char (S, 1) in '0' .. '9'
                        or else (Peek_Char (S, 1) in '+' | '-'
                                 and then Peek_Char (S, 2) in '0' .. '9'))
            then
               Advance (S, 2);
               while Peek_Char (S) in '0' .. '9' loop
                  Advance (S);
               end loop;
            end if;
            declare
               Image : constant String := Slice (S.Text, Start, S.Pos - 1);
               Clean : Unbounded_String;
            begin
               for C of Image loop
                  if C /= '_' then
                     Append (Clean, C);
                  end if;
               end loop;
               T.Kind := T_Float;
               T.Fval := Long_Float'Value (To_String (Clean));
            exception
               when Constraint_Error =>
                  Fail (S, "bad float");
            end;
         else
            Set_Int;
         end if;
      end;
   end Number_Token;

   function Next_Token (S : in out Source) return Token is
      T : Token;
   begin
      T.Layout := Skip_Layout (S);
      T.Line := S.Line;
      if At_EOF (S) then
         T.Kind := T_EOF;
         return T;
      end if;
      declare
         C : constant Character := Peek_Char (S);
         Start : constant Positive := S.Pos;
      begin
         case C is
            when '0' .. '9' =>
               Number_Token (S, T);
            when '_' | 'A' .. 'Z' =>
               while Is_Alnum (Peek_Char (S)) and then not At_EOF (S) loop
                  Advance (S);
               end loop;
               T.Kind := T_Var;
               T.Text := To_Unbounded_String (Slice (S.Text, Start, S.Pos - 1));
            when 'a' .. 'z' =>
               while Is_Alnum (Peek_Char (S)) and then not At_EOF (S) loop
                  Advance (S);
               end loop;
               T.Kind := T_Name;
               T.Text := To_Unbounded_String (Slice (S.Text, Start, S.Pos - 1));
            when ''' =>
               Advance (S);
               T.Kind := T_Name;
               T.Quoted := True;
               T.Text := To_Unbounded_String (Quoted_Text (S, '''));
            when '"' =>
               Advance (S);
               T.Kind := T_String;
               T.Text := To_Unbounded_String (Quoted_Text (S, '"'));
            when '`' =>
               Advance (S);
               T.Kind := T_Back;
               T.Text := To_Unbounded_String (Quoted_Text (S, '`'));
            when '(' => Advance (S); T.Kind := T_Open;
            when ')' => Advance (S); T.Kind := T_Close;
            when '[' => Advance (S); T.Kind := T_Open_List;
            when ']' => Advance (S); T.Kind := T_Close_List;
            when '{' => Advance (S); T.Kind := T_Open_Curly;
            when '}' => Advance (S); T.Kind := T_Close_Curly;
            when ',' => Advance (S); T.Kind := T_Comma;
            when '|' =>
               Advance (S);
               if Peek_Char (S) = '|' then
                  Advance (S);
                  T.Kind := T_Name;
                  T.Text := To_Unbounded_String ("||");
               else
                  T.Kind := T_Bar;
               end if;
            when '!' | ';' =>
               Advance (S);
               T.Kind := T_Name;
               T.Text := To_Unbounded_String ((1 => C));
            when others =>
               if C = '.' and then
                 (At_EOF (S, 1) or else Is_Layout (Peek_Char (S, 1))
                  or else Peek_Char (S, 1) = '%')
               then
                  Advance (S);
                  T.Kind := T_End;
               elsif Is_Symbol (C) then
                  while not At_EOF (S) and then Is_Symbol (Peek_Char (S)) loop
                     Advance (S);
                  end loop;
                  T.Kind := T_Name;
                  T.Text :=
                    To_Unbounded_String (Slice (S.Text, Start, S.Pos - 1));
               elsif Character'Pos (C) >= 128 then
                  --  Treat other Unicode letters as lower-case letters.
                  while Is_Alnum (Peek_Char (S)) and then not At_EOF (S) loop
                     Advance (S);
                  end loop;
                  T.Kind := T_Name;
                  T.Text :=
                    To_Unbounded_String (Slice (S.Text, Start, S.Pos - 1));
               else
                  Fail (S, "unexpected character '" & C & "'");
               end if;
         end case;
      end;
      return T;
   end Next_Token;

   ---------------------------------------------------------------------
   --  Parser
   ---------------------------------------------------------------------

   package Var_Vectors is new Ada.Containers.Vectors (Positive, Var_Entry);
   package Cell_Vectors is new Ada.Containers.Vectors (Positive, Cell);

   type Parser is record
      Src  : Source;
      Tok  : Token;
      Vars : Var_Vectors.Vector;
   end record;

   procedure Shift (P : in out Parser) is
   begin
      P.Tok := Next_Token (P.Src);
   end Shift;

   procedure Expect (P : in out Parser; K : Token_Kind; What : String) is
   begin
      if P.Tok.Kind /= K then
         Fail (P.Src, What & " expected");
      end if;
      Shift (P);
   end Expect;

   function Variable (P : in out Parser; Name : String) return Cell is
   begin
      if Name = "_" then
         return New_Var;
      end if;
      declare
         A : constant Atom_Id := Intern (Name);
      begin
         for I in 1 .. Natural (P.Vars.Length) loop
            if P.Vars (I).Name = A then
               P.Vars (I).Uses := P.Vars (I).Uses + 1;
               return P.Vars (I).Value;
            end if;
         end loop;
         declare
            V : constant Cell := New_Var;
         begin
            P.Vars.Append (Var_Entry'(Name => A, Value => V, Uses => 1));
            return V;
         end;
      end;
   end Variable;

   function Quoted_Term (Text : String; Mode : Quote_Mode) return Cell is
   begin
      if Mode = As_Atom then
         return Mk_Atom (Intern (Text));
      end if;
      declare
         Items : Cell_Vectors.Vector;
         Pos   : Positive := Text'First;
         Code  : Natural;
      begin
         while Pos <= Text'Last loop
            declare
               Start : constant Positive := Pos;
            begin
               Prolog.Text.Decode (Text, Pos, Code);
               if Mode = As_Codes then
                  Items.Append (Mk_Int (Long_Long_Integer (Code)));
               else
                  Items.Append (Mk_Atom (Intern (Text (Start .. Pos - 1))));
               end if;
            end;
         end loop;
         declare
            Arr : Cell_Array (1 .. Natural (Items.Length));
         begin
            for I in Arr'Range loop
               Arr (I) := Items (I);
            end loop;
            return Mk_List (Arr, Mk_Atom (Known.Nil));
         end;
      end;
   end Quoted_Term;

   function Starts_Term (T : Token) return Boolean is
     (T.Kind not in T_Close | T_Close_List | T_Close_Curly | T_Comma
                  | T_Bar | T_End | T_EOF);

   procedure Parse (P : in out Parser; Max : Natural;
                    Result : out Cell; Prec : out Natural);

   function Parse_Arg (P : in out Parser) return Cell is
      R : Cell;
      N : Natural;
   begin
      Parse (P, 999, R, N);
      return R;
   end Parse_Arg;

   function Parse_Args (P : in out Parser) return Cell_Array is
      Items : Cell_Vectors.Vector;
   begin
      loop
         Items.Append (Parse_Arg (P));
         exit when P.Tok.Kind /= T_Comma;
         Shift (P);
      end loop;
      Expect (P, T_Close, "')'");
      declare
         Arr : Cell_Array (1 .. Natural (Items.Length));
      begin
         for I in Arr'Range loop
            Arr (I) := Items (I);
         end loop;
         return Arr;
      end;
   end Parse_Args;

   --  Does an open parenthesis follow the current token with no layout
   --  between them? Reads ahead on a copy of the source, so nothing is
   --  consumed.
   function Functional_Next (P : Parser) return Boolean is
      Ahead : Source := P.Src;
   begin
      declare
         T : constant Token := Next_Token (Ahead);
      begin
         return T.Kind = T_Open and then not T.Layout;
      end;
   exception
      when Bad => return False;
   end Functional_Next;

   --  Is the current token a name that works as an infix or postfix
   --  operator here? Used to decide that a prefix operator is an atom.
   --  A name followed directly by "(" is a compound term in functional
   --  notation, not an operator (ISO 6.3.4.2): "\+ is(X, 1)" is
   --  \+(is(X, 1)).
   function Infix_Next (P : Parser) return Boolean is
   begin
      case P.Tok.Kind is
         when T_Comma | T_Bar => return True;
         when T_Name =>
            declare
               A : constant Atom_Id := Intern (To_String (P.Tok.Text));
            begin
               return (Lookup (A, Infix).Priority > 0
                       or else Lookup (A, Postfix).Priority > 0)
                 and then not Functional_Next (P);
            end;
         when others => return False;
      end case;
   end Infix_Next;

   procedure Primary (P : in out Parser; Max : Natural;
                      Result : out Cell; Prec : out Natural) is
      T : constant Token := P.Tok;
   begin
      Prec := 0;
      case T.Kind is
         when T_Int =>
            if T.Min_Magnitude then
               Fail (P.Src, "integer too large (no bignums yet)");
            end if;
            Shift (P);
            Result := Mk_Int (T.Ival);
         when T_Float =>
            Shift (P);
            Result := Mk_Float (T.Fval);
         when T_Var =>
            Shift (P);
            Result := Variable (P, To_String (T.Text));
         when T_String =>
            Shift (P);
            Result := Quoted_Term (To_String (T.Text), Double_Quotes);
         when T_Back =>
            Shift (P);
            Result := Quoted_Term (To_String (T.Text), Back_Quotes);
         when T_Open =>
            Shift (P);
            Parse (P, 1200, Result, Prec);
            Prec := 0;
            Expect (P, T_Close, "')'");
         when T_Open_List =>
            Shift (P);
            if P.Tok.Kind = T_Close_List then
               Shift (P);
               Result := Mk_Atom (Known.Nil);
               if P.Tok.Kind = T_Open and then not P.Tok.Layout then
                  Shift (P);
                  Result := Mk_Struct (Known.Nil, Parse_Args (P));
               end if;
               return;
            end if;
            declare
               Items : Cell_Vectors.Vector;
               Tail  : Cell := Mk_Atom (Known.Nil);
            begin
               loop
                  Items.Append (Parse_Arg (P));
                  exit when P.Tok.Kind /= T_Comma;
                  Shift (P);
               end loop;
               if P.Tok.Kind = T_Bar then
                  Shift (P);
                  Tail := Parse_Arg (P);
               end if;
               Expect (P, T_Close_List, "']'");
               declare
                  Arr : Cell_Array (1 .. Natural (Items.Length));
               begin
                  for I in Arr'Range loop
                     Arr (I) := Items (I);
                  end loop;
                  Result := Mk_List (Arr, Tail);
               end;
            end;
         when T_Open_Curly =>
            Shift (P);
            if P.Tok.Kind = T_Close_Curly then
               Shift (P);
               Result := Mk_Atom (Known.Curly);
               if P.Tok.Kind = T_Open and then not P.Tok.Layout then
                  Shift (P);
                  Result := Mk_Struct (Known.Curly, Parse_Args (P));
               end if;
               return;
            end if;
            declare
               Inner : Cell;
               N     : Natural;
            begin
               Parse (P, 1200, Inner, N);
               Expect (P, T_Close_Curly, "'}'");
               Result := Mk_Struct (Known.Curly, (1 => Inner));
            end;
         when T_Name | T_Bar =>
            declare
               Text : constant String :=
                 (if T.Kind = T_Bar then "|" else To_String (T.Text));
               A    : constant Atom_Id := Intern (Text);
            begin
               Shift (P);
               if P.Tok.Kind = T_Open and then not P.Tok.Layout then
                  Shift (P);
                  Result := Mk_Struct (A, Parse_Args (P));
                  return;
               end if;
               if A = Known.Minus and then not T.Quoted
                 and then P.Tok.Kind in T_Int | T_Float
                 and then not P.Tok.Layout
               then
                  if P.Tok.Kind = T_Int then
                     Result := Mk_Int
                       (if P.Tok.Min_Magnitude then P.Tok.Ival
                        else -P.Tok.Ival);
                  else
                     Result := Mk_Float (-P.Tok.Fval);
                  end if;
                  Shift (P);
                  return;
               end if;
               declare
                  Def : constant Op_Def := Lookup (A, Prefix);
               begin
                  if Def.Priority > 0 and then Starts_Term (P.Tok)
                    and then not Infix_Next (P)
                  then
                     declare
                        Pri     : Natural := Def.Priority;
                        Arg_Max : Natural;
                        Operand : Cell;
                        N       : Natural;
                     begin
                        if Pri > Max then
                           Pri := 999;
                        end if;
                        Arg_Max := (if Def.Kind = FY then Pri else Pri - 1);
                        Parse (P, Arg_Max, Operand, N);
                        Result := Mk_Struct (A, (1 => Operand));
                        Prec := Pri;
                        return;
                     end;
                  end if;
                  Result := Mk_Atom (A);
                  if Is_Op (A) then
                     declare
                        Pri : constant Natural := Natural'Max
                          (Def.Priority,
                           Natural'Max (Lookup (A, Infix).Priority,
                                        Lookup (A, Postfix).Priority));
                     begin
                        Prec := (if Pri <= Max then Pri else 0);
                     end;
                  end if;
               end;
            end;
         when T_End =>
            Fail (P.Src, "unexpected end of clause");
         when T_EOF =>
            Fail (P.Src, "unexpected end of file");
         when others =>
            Fail (P.Src, "unexpected token");
      end case;
   end Primary;

   procedure Parse (P : in out Parser; Max : Natural;
                    Result : out Cell; Prec : out Natural) is
      Left      : Cell;
      Left_Prec : Natural;
   begin
      Primary (P, Max, Left, Left_Prec);
      loop
         declare
            Name : Atom_Id;
         begin
            case P.Tok.Kind is
               when T_Comma => Name := Known.Comma;
               when T_Bar => Name := Known.Bar;
               when T_Name => Name := Intern (To_String (P.Tok.Text));
               when others => exit;
            end case;
            declare
               Inf  : constant Op_Def := Lookup (Name, Infix);
               Post : constant Op_Def := Lookup (Name, Postfix);
            begin
               if Inf.Priority > 0 and then Inf.Priority <= Max then
                  declare
                     Left_Max : constant Natural :=
                       (if Inf.Kind = YFX then Inf.Priority
                        else Inf.Priority - 1);
                     Right_Max : constant Natural :=
                       (if Inf.Kind = XFY then Inf.Priority
                        else Inf.Priority - 1);
                     Right : Cell;
                     N     : Natural;
                  begin
                     exit when Left_Prec > Left_Max;
                     Shift (P);
                     Parse (P, Right_Max, Right, N);
                     if Name = Known.Bar then
                        Name := Known.Semicolon;
                     end if;
                     Left := Mk_Pair (Name, Left, Right);
                     Left_Prec := Inf.Priority;
                  end;
               elsif Post.Priority > 0 and then Post.Priority <= Max then
                  declare
                     Left_Max : constant Natural :=
                       (if Post.Kind = YF then Post.Priority
                        else Post.Priority - 1);
                  begin
                     exit when Left_Prec > Left_Max;
                     Shift (P);
                     Left := Mk_Struct (Name, (1 => Left));
                     Left_Prec := Post.Priority;
                  end;
               else
                  exit;
               end if;
            end;
         end;
      end loop;
      Result := Left;
      Prec := Left_Prec;
   end Parse;

   function Read (S : in out Source) return Read_Result is
      P : Parser;
      R : Read_Result;
      N : Natural;
   begin
      P.Src := S;
      Shift (P);
      R.Line := P.Tok.Line;
      if P.Tok.Kind = T_EOF then
         S := P.Src;
         R.At_End := True;
         R.Term := Mk_Atom (Known.End_Of_File);
         return R;
      end if;
      begin
         Parse (P, 1200, R.Term, N);
         if P.Tok.Kind /= T_End then
            Fail (P.Src, "operator expected");
         end if;
      exception
         when Bad =>
            --  Resynchronise after the next end token.
            S := P.Src;
            begin
               while P.Tok.Kind not in T_End | T_EOF loop
                  P.Tok := Next_Token (S);
               end loop;
            exception
               when Bad => S.Pos := Length (S.Text) + 1;
            end;
            raise Syntax_Error with Last_Error;
      end;
      S := P.Src;
      if not P.Vars.Is_Empty then
         R.Vars := new Var_List (1 .. Natural (P.Vars.Length));
         for I in R.Vars'Range loop
            R.Vars (I) := P.Vars (I);
         end loop;
      end if;
      return R;
   end Read;

   function Parse_Text (Text : String) return Cell is
      S : Source;
      R : Read_Result;
   begin
      declare
         Trimmed : constant String := Text;
         Last    : Natural := Trimmed'Last;
      begin
         while Last >= Trimmed'First and then Is_Layout (Trimmed (Last)) loop
            Last := Last - 1;
         end loop;
         if Last >= Trimmed'First and then Trimmed (Last) = '.' then
            Open (S, Trimmed (Trimmed'First .. Last) & " ");
         else
            Open (S, Trimmed (Trimmed'First .. Last) & " . ");
         end if;
      end;
      R := Read (S);
      return R.Term;
   end Parse_Text;

end Prolog.Reader;
