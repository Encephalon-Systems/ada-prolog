with Ada.Numerics.Long_Elementary_Functions;
use Ada.Numerics.Long_Elementary_Functions;
with Ada.Numerics;
with Ada.Unchecked_Conversion;
with Interfaces;
with Prolog.Atoms;  use Prolog.Atoms;
with Prolog.Errors; use Prolog.Errors;
with Prolog.Known;

package body Prolog.Arith is

   subtype LLI is Long_Long_Integer;

   function Bits is new Ada.Unchecked_Conversion
     (Interfaces.Unsigned_64, Long_Float);
   Infinity : constant Long_Float := Bits (16#7FF0_0000_0000_0000#);
   Not_A_Number : constant Long_Float := Bits (16#7FF8_0000_0000_0000#);

   function To_Float (C : Cell) return Long_Float is
     (if C.T = Int then Long_Float (C.Ival) else C.Fval);

   function Check (F : Long_Float) return Cell is
   begin
      if F /= F then
         Evaluation_Error ("undefined");
      elsif F > Long_Float'Last or else F < Long_Float'First then
         Evaluation_Error ("float_overflow");
      end if;
      return Mk_Float (F);
   end Check;

   function Need_Int (C : Cell) return LLI is
   begin
      if C.T /= Int then
         Type_Error ("integer", C);
      end if;
      return C.Ival;
   end Need_Int;

   function Floor_Div (A, B : LLI) return LLI is
      Q : constant LLI := A / B;
   begin
      if (A mod B /= 0) and then ((A < 0) /= (B < 0)) then
         return Q - 1;
      end if;
      return Q;
   end Floor_Div;

   function To_Integer (F : Long_Float) return Cell is
   begin
      if F > Long_Float (LLI'Last) or else F < Long_Float (LLI'First) then
         Evaluation_Error ("int_overflow");
      end if;
      return Mk_Int (LLI (F));
   end To_Integer;

   function Int_Power (Base, Exp : LLI) return LLI is
      Result : LLI := 1;
      B      : LLI := Base;
      E      : LLI := Exp;
   begin
      while E > 0 loop
         if E mod 2 = 1 then
            Result := Result * B;
         end if;
         E := E / 2;
         if E > 0 then
            B := B * B;
         end if;
      end loop;
      return Result;
   end Int_Power;

   function Eval_1 (Name : String; X : Cell) return Cell is
   begin
      if Name = "-" then
         return (if X.T = Int then Mk_Int (-X.Ival) else Mk_Float (-X.Fval));
      elsif Name = "+" then
         return X;
      elsif Name = "abs" then
         return (if X.T = Int then Mk_Int (abs X.Ival)
                 else Mk_Float (abs X.Fval));
      elsif Name = "sign" then
         if X.T = Int then
            return Mk_Int (if X.Ival > 0 then 1 elsif X.Ival < 0 then -1
                           else 0);
         end if;
         return Mk_Float (if X.Fval > 0.0 then 1.0 elsif X.Fval < 0.0
                          then -1.0 else 0.0);
      elsif Name = "\" then
         return Mk_Int (-1 - Need_Int (X));
      elsif Name = "msb" then
         declare
            V : LLI := Need_Int (X);
            N : LLI := -1;
         begin
            while V > 0 loop
               V := V / 2;
               N := N + 1;
            end loop;
            return Mk_Int (N);
         end;
      elsif Name = "float" then
         return Mk_Float (To_Float (X));
      elsif Name = "integer" then
         return (if X.T = Int then X
                 else To_Integer (Long_Float'Rounding (X.Fval)));
      elsif Name in "truncate" | "round" | "ceiling" | "floor" then
         if X.T = Int then
            return X;
         end if;
         return To_Integer
           (if Name = "truncate" then Long_Float'Truncation (X.Fval)
            elsif Name = "round" then Long_Float'Rounding (X.Fval)
            elsif Name = "ceiling" then Long_Float'Ceiling (X.Fval)
            else Long_Float'Floor (X.Fval));
      elsif Name = "float_integer_part" then
         return Mk_Float (Long_Float'Truncation (To_Float (X)));
      elsif Name = "float_fractional_part" then
         return Mk_Float (To_Float (X) - Long_Float'Truncation (To_Float (X)));
      elsif Name = "sqrt" then
         if To_Float (X) < 0.0 then
            Evaluation_Error ("undefined");
         end if;
         return Check (Sqrt (To_Float (X)));
      elsif Name = "sin" then
         return Check (Sin (To_Float (X)));
      elsif Name = "cos" then
         return Check (Cos (To_Float (X)));
      elsif Name = "tan" then
         return Check (Tan (To_Float (X)));
      elsif Name = "asin" then
         return Check (Arcsin (To_Float (X)));
      elsif Name = "acos" then
         return Check (Arccos (To_Float (X)));
      elsif Name = "atan" then
         return Check (Arctan (To_Float (X)));
      elsif Name = "exp" then
         return Check (Exp (To_Float (X)));
      elsif Name = "log" then
         if To_Float (X) <= 0.0 then
            Evaluation_Error ("undefined");
         end if;
         return Check (Log (To_Float (X)));
      end if;
      Type_Error ("evaluable", Mk_Pair (Known.Slash, Mk_Atom (Intern (Name)),
                                        Mk_Int (1)));
   end Eval_1;

   function Eval_2 (Name : String; X, Y : Cell) return Cell is
      Both_Int : constant Boolean := X.T = Int and then Y.T = Int;
   begin
      if Name = "+" then
         return (if Both_Int then Mk_Int (X.Ival + Y.Ival)
                 else Check (To_Float (X) + To_Float (Y)));
      elsif Name = "-" then
         return (if Both_Int then Mk_Int (X.Ival - Y.Ival)
                 else Check (To_Float (X) - To_Float (Y)));
      elsif Name = "*" then
         return (if Both_Int then Mk_Int (X.Ival * Y.Ival)
                 else Check (To_Float (X) * To_Float (Y)));
      elsif Name = "/" then
         if To_Float (Y) = 0.0 then
            Evaluation_Error ("zero_divisor");
         end if;
         return Check (To_Float (X) / To_Float (Y));
      elsif Name in "//" | "mod" | "rem" | "div" then
         declare
            A : constant LLI := Need_Int (X);
            B : constant LLI := Need_Int (Y);
         begin
            if B = 0 then
               Evaluation_Error ("zero_divisor");
            end if;
            return Mk_Int
              (if Name = "//" then A / B
               elsif Name = "rem" then A rem B
               elsif Name = "mod" then A mod B
               else Floor_Div (A, B));
         end;
      elsif Name = "min" then
         return (if Compare_Values (X, Y) <= 0 then X else Y);
      elsif Name = "max" then
         return (if Compare_Values (X, Y) >= 0 then X else Y);
      elsif Name = "**" then
         if Both_Int then
            if Y.Ival < 0 then
               if X.Ival in 1 | -1 then
                  return Mk_Int (if Y.Ival mod 2 = 0 then 1 else X.Ival);
               end if;
               Type_Error ("float", X);
            end if;
            return Mk_Int (Int_Power (X.Ival, Y.Ival));
         end if;
         return Check (To_Float (X) ** To_Float (Y));
      elsif Name = "^" then
         if Both_Int then
            if Y.Ival < 0 then
               if X.Ival in 1 | -1 then
                  return Mk_Int (if Y.Ival mod 2 = 0 then 1 else X.Ival);
               elsif X.Ival = 0 then
                  Evaluation_Error ("zero_divisor");
               end if;
               Type_Error ("float", X);
            end if;
            return Mk_Int (Int_Power (X.Ival, Y.Ival));
         end if;
         return Check (To_Float (X) ** To_Float (Y));
      elsif Name = "atan2" or else Name = "atan" then
         return Check (Arctan (To_Float (X), To_Float (Y)));
      elsif Name = "log" then
         return Check (Log (To_Float (Y)) / Log (To_Float (X)));
      elsif Name = ">>" then
         return Mk_Int (Floor_Div (Need_Int (X), 2 ** Natural (Need_Int (Y))));
      elsif Name = "<<" then
         return Mk_Int (Need_Int (X) * 2 ** Natural (Need_Int (Y)));
      elsif Name in "/\" | "\/" | "xor" then
         declare
            type U is mod 2 ** 64;
            A : constant U := U'Mod (Need_Int (X));
            B : constant U := U'Mod (Need_Int (Y));
            R : constant U :=
              (if Name = "/\" then A and B
               elsif Name = "\/" then A or B else A xor B);
         begin
            return Mk_Int (if R >= 2 ** 63 then -LLI (not R) - 1
                           else LLI (R));
         end;
      elsif Name = "gcd" then
         declare
            A : LLI := abs Need_Int (X);
            B : LLI := abs Need_Int (Y);
            T : LLI;
         begin
            while B /= 0 loop
               T := A mod B;
               A := B;
               B := T;
            end loop;
            return Mk_Int (A);
         end;
      elsif Name = "copysign" then
         return Mk_Float (Long_Float'Copy_Sign (To_Float (X), To_Float (Y)));
      end if;
      Type_Error ("evaluable", Mk_Pair (Known.Slash, Mk_Atom (Intern (Name)),
                                        Mk_Int (2)));
   end Eval_2;

   function Eval (T : Cell) return Cell is
      X : constant Cell := Deref (T);
   begin
      case X.T is
         when Int | Flt =>
            return X;
         when Ref =>
            Instantiation;
         when Atm =>
            declare
               N : constant String := Name (X.Atom);
            begin
               if N = "pi" then
                  return Mk_Float (Ada.Numerics.Pi);
               elsif N = "e" then
                  return Mk_Float (Ada.Numerics.e);
               elsif N = "inf" or else N = "infinite" then
                  return Mk_Float (Infinity);
               elsif N = "nan" then
                  return Mk_Float (Not_A_Number);
               elsif N = "epsilon" then
                  return Mk_Float (Long_Float'Model_Epsilon);
               elsif N = "max_tagged_integer" then
                  return Mk_Int (LLI'Last);
               elsif N = "min_tagged_integer" then
                  return Mk_Int (LLI'First);
               elsif N = "[]" then
                  Type_Error ("evaluable", X);
               end if;
               Type_Error ("evaluable", Mk_Pair (Known.Slash, X, Mk_Int (0)));
            end;
         when Str =>
            declare
               N : constant Natural := Arity (X);
               F : constant String := Name (Functor (X));
            begin
               if N = 1 then
                  return Eval_1 (F, Eval (Arg (X, 1)));
               elsif N = 2 and then F = "[|]" then
                  --  "a" evaluates to its code: [X] is X.
                  if Is_Atom (Deref (Arg (X, 2)), Known.Nil) then
                     return Eval (Arg (X, 1));
                  end if;
               elsif N = 2 then
                  return Eval_2 (F, Eval (Arg (X, 1)), Eval (Arg (X, 2)));
               end if;
               Type_Error ("evaluable",
                           Mk_Pair (Known.Slash, Mk_Atom (Functor (X)),
                                    Mk_Int (LLI (N))));
            end;
         when others =>
            Type_Error ("evaluable", X);
      end case;
   exception
      when Constraint_Error =>
         Evaluation_Error ("int_overflow");
   end Eval;

   function Compare_Values (A, B : Cell) return Integer is
   begin
      if A.T = Int and then B.T = Int then
         return (if A.Ival < B.Ival then -1 elsif A.Ival > B.Ival then 1
                 else 0);
      end if;
      declare
         FA : constant Long_Float := To_Float (A);
         FB : constant Long_Float := To_Float (B);
      begin
         return (if FA < FB then -1 elsif FA > FB then 1 else 0);
      end;
   end Compare_Values;

end Prolog.Arith;
