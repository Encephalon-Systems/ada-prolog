with Ada.Long_Float_Text_IO;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Prolog.Atoms;          use Prolog.Atoms;
with Prolog.Known;
with Prolog.Ops;            use Prolog.Ops;

package body Prolog.Writer is

   function Is_Symbol (C : Character) return Boolean is
     (C in '+' | '-' | '*' | '/' | '\' | '^' | '<' | '>' | '=' | '~' | ':'
         | '.' | '?' | '@' | '#' | '&' | '$');

   function Is_Alnum (C : Character) return Boolean is
     (C in 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '_'
      or else Character'Pos (C) >= 128);

   function Trim (S : String) return String is
     (Ada.Strings.Fixed.Trim (S, Ada.Strings.Both));

   ---------------------------------------------------------------------
   --  Floats
   ---------------------------------------------------------------------

   function Float_Image (F : Long_Float) return String is
      Buffer : String (1 .. 40);
   begin
      if F /= F then
         return "nan";
      elsif F > Long_Float'Last then
         return "inf";
      elsif F < Long_Float'First then
         return "-inf";
      elsif F = 0.0 then
         return "0.0";
      end if;
      --  Find the fewest significant digits that read back exactly.
      for Sig in 1 .. 17 loop
         Ada.Long_Float_Text_IO.Put (Buffer, F, Aft => Sig - 1, Exp => 3);
         if Long_Float'Value (Trim (Buffer)) = F or else Sig = 17 then
            declare
               Text  : constant String := Trim (Buffer);
               E_At  : constant Natural := Ada.Strings.Fixed.Index (Text, "E");
               Mant  : constant String := Text (Text'First .. E_At - 1);
               Exp   : constant Integer :=
                 Integer'Value (Text (E_At + 1 .. Text'Last));
               Neg   : constant Boolean := Mant (Mant'First) = '-';
               Digs  : Unbounded_String;
            begin
               for C of Mant loop
                  if C in '0' .. '9' then
                     Append (Digs, C);
                  end if;
               end loop;
               --  Drop trailing zeros, keeping one digit.
               while Length (Digs) > 1
                 and then Element (Digs, Length (Digs)) = '0'
               loop
                  Delete (Digs, Length (Digs), Length (Digs));
               end loop;
               declare
                  D    : constant String := To_String (Digs);
                  Sign : constant String := (if Neg then "-" else "");
               begin
                  if Exp >= -5 and then Exp < 16 then
                     if Exp >= 0 then
                        declare
                           Int_Part : constant String :=
                             (if D'Length >= Exp + 1 then D (1 .. Exp + 1)
                              else D & (1 .. Exp + 1 - D'Length => '0'));
                           Frac : constant String :=
                             (if D'Length > Exp + 1
                              then D (Exp + 2 .. D'Last) else "0");
                        begin
                           return Sign & Int_Part & "." & Frac;
                        end;
                     else
                        return Sign & "0." & (1 .. -Exp - 1 => '0') & D;
                     end if;
                  else
                     return Sign & D (1 .. 1) & "."
                       & (if D'Length > 1 then D (2 .. D'Last) else "0")
                       & "e" & Trim (Exp'Image);
                  end if;
               end;
            end;
         end if;
      end loop;
      return "0.0";
   end Float_Image;

   ---------------------------------------------------------------------
   --  Atoms
   ---------------------------------------------------------------------

   function Needs_Quotes (S : String) return Boolean is
   begin
      if S = "[]" or else S = "{}" or else S = "!" or else S = ";" then
         return False;
      elsif S'Length = 0 then
         return True;
      elsif S (S'First) in 'a' .. 'z'
        or else Character'Pos (S (S'First)) >= 128
      then
         for C of S loop
            if not Is_Alnum (C) then
               return True;
            end if;
         end loop;
         return False;
      elsif Is_Symbol (S (S'First)) then
         if S = "." then
            return True;
         end if;
         for C of S loop
            if not Is_Symbol (C) then
               return True;
            end if;
         end loop;
         return False;
      else
         return True;
      end if;
   end Needs_Quotes;

   function Atom_Image (Name : String; Quoted : Boolean) return String is
   begin
      if not Quoted or else not Needs_Quotes (Name) then
         return Name;
      end if;
      declare
         R : Unbounded_String := To_Unbounded_String ("'");
      begin
         for C of Name loop
            case C is
               when ''' => Append (R, "\'");
               when '\' => Append (R, "\\");
               when ASCII.LF => Append (R, "\n");
               when ASCII.HT => Append (R, "\t");
               when ASCII.CR => Append (R, "\r");
               when ASCII.NUL .. ASCII.BS | ASCII.VT | ASCII.FF
                  | ASCII.SO .. ASCII.US | ASCII.DEL =>
                  declare
                     Hex : constant String := "0123456789abcdef";
                     V   : constant Natural := Character'Pos (C);
                  begin
                     Append (R, "\x");
                     if V >= 16 then
                        Append (R, Hex (V / 16 + 1));
                     end if;
                     Append (R, Hex (V mod 16 + 1));
                     Append (R, "\");
                  end;
               when others => Append (R, C);
            end case;
         end loop;
         Append (R, "'");
         return To_String (R);
      end;
   end Atom_Image;

   ---------------------------------------------------------------------
   --  Terms
   ---------------------------------------------------------------------

   function Var_Name (N : Long_Long_Integer) return String is
      Letter : constant Character :=
        Character'Val (Character'Pos ('A') + Integer (N mod 26));
   begin
      if N < 26 then
         return (1 => Letter);
      end if;
      return Letter & Trim (Long_Long_Integer'Image (N / 26));
   end Var_Name;

   function Image_At (T : Cell; Max : Natural; Opt : Options) return String;

   function Operand_Image (T : Cell; Max : Natural; Opt : Options)
     return String;
   --  An operand of an operator. An atom that is itself an operator is
   --  bracketed, as Scryer does: (is)/2, (-)-(+), a=(:-).

   function Starts_Symbolic (S : String) return Boolean is
     (S'Length > 0 and then Is_Symbol (S (S'First)));

   function Ends_Symbolic (S : String) return Boolean is
     (S'Length > 0 and then Is_Symbol (S (S'Last)));

   function Alpha_Name (S : String) return Boolean is
     (S'Length > 0 and then Is_Alnum (S (S'First)));

   function Args_Image (T : Cell; Opt : Options) return String is
      R : Unbounded_String;
   begin
      for I in 1 .. Arity (T) loop
         if I > 1 then
            Append (R, ",");
         end if;
         Append (R, Image_At (Arg (T, I), 999, Opt));
      end loop;
      return To_String (R);
   end Args_Image;

   function List_Image (T : Cell; Opt : Options) return String is
      R : Unbounded_String := To_Unbounded_String ("[");
      X : Cell := T;
   begin
      loop
         Append (R, Image_At (Arg (X, 1), 999, Opt));
         X := Deref (Arg (X, 2));
         if Is_Struct (X, Known.Dot, 2) then
            Append (R, ",");
         elsif Is_Atom (X, Known.Nil) then
            exit;
         else
            Append (R, "|" & Image_At (X, 999, Opt));
            exit;
         end if;
      end loop;
      Append (R, "]");
      return To_String (R);
   end List_Image;

   function Operand_Image (T : Cell; Max : Natural; Opt : Options)
     return String
   is
      A : constant Cell := Deref (T);
   begin
      if A.T = Atm and then Is_Op (A.Atom) and then A.Atom /= Known.Bar then
         return "(" & Atom_Image (Name (A.Atom), Opt.Quoted) & ")";
      end if;
      return Image_At (A, Max, Opt);
   end Operand_Image;

   function Image_At (T : Cell; Max : Natural; Opt : Options) return String is
      X : constant Cell := Deref (T);
   begin
      case X.T is
         when Ref =>
            return "_" & Trim (X.Addr'Image);
         when Int =>
            return Trim (X.Ival'Image);
         when Flt =>
            return Float_Image (X.Fval);
         when Atm =>
            return Atom_Image (Name (X.Atom), Opt.Quoted);
         when Str =>
            null;
         when others =>
            return "?";
      end case;

      declare
         F     : constant Atom_Id := Functor (X);
         N     : constant Natural := Arity (X);
         FName : constant String := Atom_Image (Name (F), Opt.Quoted);
      begin
         if F = Known.Dot and then N = 2 then
            return List_Image (X, Opt);
         end if;
         if Opt.Ignore_Ops then
            return FName & "(" & Args_Image (X, Opt) & ")";
         end if;
         if F = Known.Curly and then N = 1 then
            return "{" & Image_At (Arg (X, 1), 1200, Opt) & "}";
         end if;
         if Opt.Number_Vars and then N = 1 and then Name (F) = "$VAR" then
            declare
               A : constant Cell := Deref (Arg (X, 1));
            begin
               if A.T = Int and then A.Ival >= 0 then
                  return Var_Name (A.Ival);
               end if;
            end;
         end if;

         if N = 2 then
            declare
               Def : constant Op_Def := Lookup (F, Infix);
            begin
               if Def.Priority > 0 then
                  declare
                     P  : constant Natural := Def.Priority;
                     LM : constant Natural :=
                       (if Def.Kind = YFX then P else P - 1);
                     RM : constant Natural :=
                       (if Def.Kind = XFY then P else P - 1);
                     L  : constant String := Operand_Image (Arg (X, 1), LM, Opt);
                     R  : constant String := Operand_Image (Arg (X, 2), RM, Opt);
                     Op : constant String :=
                       (if F = Known.Comma then ","
                        elsif Alpha_Name (FName) then " " & FName & " "
                        else FName);
                     Gap_L : constant String :=
                       (if Op'Length > 0 and then Is_Symbol (Op (Op'First))
                          and then Ends_Symbolic (L) then " " else "");
                     Gap_R : constant String :=
                       (if Op'Length > 0 and then Op (Op'Last) /= ' '
                          and then (Starts_Symbolic (R)
                                    or else (Alpha_Name (FName)
                                             and then R'Length > 0))
                        then " " else "");
                     S : constant String := L & Gap_L & Op & Gap_R & R;
                  begin
                     return (if P > Max then "(" & S & ")" else S);
                  end;
               end if;
            end;
         end if;

         if N = 1 then
            declare
               Pre  : constant Op_Def := Lookup (F, Prefix);
               Post : constant Op_Def := Lookup (F, Postfix);
            begin
               if Pre.Priority > 0 then
                  declare
                     P  : constant Natural := Pre.Priority;
                     AM : constant Natural :=
                       (if Pre.Kind = FY then P else P - 1);
                     A  : constant Cell := Deref (Arg (X, 1));
                     S  : Unbounded_String;
                  begin
                     if (A.T in Int | Flt and then F in Known.Minus | Known.Plus)
                       or else (A.T = Atm and then Is_Op (A.Atom))
                     then
                        S := To_Unbounded_String
                          (FName & " (" & Image_At (A, 1200, Opt) & ")");
                     else
                        declare
                           Operand : constant String := Image_At (A, AM, Opt);
                        begin
                           if Alpha_Name (FName)
                             or else Starts_Symbolic (Operand)
                           then
                              S := To_Unbounded_String
                                (FName & " " & Operand);
                           else
                              S := To_Unbounded_String (FName & Operand);
                           end if;
                        end;
                     end if;
                     return (if P > Max then "(" & To_String (S) & ")"
                             else To_String (S));
                  end;
               elsif Post.Priority > 0 then
                  declare
                     P  : constant Natural := Post.Priority;
                     AM : constant Natural :=
                       (if Post.Kind = YF then P else P - 1);
                     S  : constant String :=
                       Operand_Image (Arg (X, 1), AM, Opt) & FName;
                  begin
                     return (if P > Max then "(" & S & ")" else S);
                  end;
               end if;
            end;
         end if;

         return FName & "(" & Args_Image (X, Opt) & ")";
      end;
   end Image_At;

   function Image (T : Cell; Opt : Options := (others => <>)) return String is
     (Image_At (T, 1200, Opt));

end Prolog.Writer;
