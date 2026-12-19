with Ada.Containers.Indefinite_Hashed_Maps;
with Ada.Long_Float_Text_IO;
with Ada.Strings.Fixed;
with Ada.Strings.Hash;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;
with Ada.Text_IO.Text_Streams;
with Prolog.Arith;
with Prolog.Atoms;          use Prolog.Atoms;
with Prolog.Engine;         use Prolog.Engine;
with Prolog.Errors;         use Prolog.Errors;
with Prolog.Known;
with Prolog.Ops;
with Prolog.Reader;
with Prolog.Terms;          use Prolog.Terms;
with Prolog.Text;
with Prolog.Writer;

package body Prolog.Builtins is

   subtype LLI is Long_Long_Integer;

   function A (S : String) return Cell is (Mk_Atom (Intern (S)));
   function Nil return Cell is (Mk_Atom (Known.Nil));

   function Trim (S : String) return String is
     (Ada.Strings.Fixed.Trim (S, Ada.Strings.Both));

   ---------------------------------------------------------------------
   --  Argument checks
   ---------------------------------------------------------------------

   function Need_Bound (C : Cell) return Cell is
      X : constant Cell := Deref (C);
   begin
      if X.T = Ref then
         Instantiation;
      end if;
      return X;
   end Need_Bound;

   function Need_Atom (C : Cell) return Atom_Id is
      X : constant Cell := Need_Bound (C);
   begin
      if X.T /= Atm then
         Type_Error ("atom", X);
      end if;
      return X.Atom;
   end Need_Atom;

   function Need_Int (C : Cell) return LLI is
      X : constant Cell := Need_Bound (C);
   begin
      if X.T /= Int then
         Type_Error ("integer", X);
      end if;
      return X.Ival;
   end Need_Int;

   function Need_List (C : Cell) return Cell_Array is
      X : constant Cell := Deref (C);
   begin
      case List_Kind (X) is
         when Proper => return List_Items (X);
         when Partial => Instantiation;
         when Not_List => Type_Error ("list", X);
      end case;
   end Need_List;

   function Text_Of_Atomic (C : Cell) return String is
   begin
      case C.T is
         when Atm => return Name (C.Atom);
         when Int => return Trim (C.Ival'Image);
         when Flt => return Prolog.Writer.Float_Image (C.Fval);
         when others => Type_Error ("atomic", C);
      end case;
   end Text_Of_Atomic;

   function To_Codes (S : String; As_Chars : Boolean) return Cell is
      Items : Cell_Array (1 .. Prolog.Text.Length (S));
      Pos   : Positive := S'First;
      Code  : Natural;
   begin
      for I in Items'Range loop
         declare
            Start : constant Positive := Pos;
         begin
            Prolog.Text.Decode (S, Pos, Code);
            Items (I) := (if As_Chars then Mk_Atom (Intern (S (Start .. Pos - 1)))
                          else Mk_Int (LLI (Code)));
         end;
      end loop;
      return Mk_List (Items, Nil);
   end To_Codes;

   --  The text of a code or char list. Raises instantiation_error if the
   --  list is partial or has unbound elements.
   function From_Codes (C : Cell) return String is
      R : Unbounded_String;
   begin
      for X of Need_List (C) loop
         if X.T = Ref then
            Instantiation;
         elsif X.T = Int then
            if X.Ival < 0 or else X.Ival > Prolog.Text.Max_Code then
               Representation_Error ("character_code");
            end if;
            Append (R, Prolog.Text.Encode (Natural (X.Ival)));
         elsif X.T = Atm and then Prolog.Text.Length (Name (X.Atom)) = 1 then
            Append (R, Name (X.Atom));
         else
            Type_Error ("character", X);
         end if;
      end loop;
      return To_String (R);
   end From_Codes;

   --  Text as a number, as number_codes/2 reads it; syntax error if not.
   function Parse_Number (S : String) return Cell is
      T : Cell;
   begin
      begin
         T := Deref (Prolog.Reader.Parse_Text (S));
      exception
         when Syntax_Error =>
            Throw (Mk_Pair (Known.Error,
                   Mk_Struct (Intern ("syntax_error"),
                              (1 => A ("illegal_number"))), New_Var));
      end;
      if Is_Struct (T, Known.Minus, 1)
        and then Deref (Arg (T, 1)).T in Int | Flt
      then
         T := Deref (Arg (T, 1));
         T := (if T.T = Int then Mk_Int (-T.Ival) else Mk_Float (-T.Fval));
      end if;
      if T.T not in Int | Flt then
         Throw (Mk_Pair (Known.Error,
                Mk_Struct (Intern ("syntax_error"),
                           (1 => A ("illegal_number"))), New_Var));
      end if;
      return T;
   end Parse_Number;

   ---------------------------------------------------------------------
   --  Unification and comparison
   ---------------------------------------------------------------------

   function BI_Unify (Args : Cell_Array) return Boolean is
     (Unify (Args (1), Args (2)));

   function BI_Not_Unify (Args : Cell_Array) return Boolean is
      Mark : constant Natural := Trail_Top;
      R    : constant Boolean := Unify (Args (1), Args (2));
   begin
      Undo_To (Mark);
      return not R;
   end BI_Not_Unify;

   function BI_Eq (Args : Cell_Array) return Boolean is
     (Compare (Args (1), Args (2)) = 0);
   function BI_Neq (Args : Cell_Array) return Boolean is
     (Compare (Args (1), Args (2)) /= 0);
   function BI_Lt (Args : Cell_Array) return Boolean is
     (Compare (Args (1), Args (2)) < 0);
   function BI_Gt (Args : Cell_Array) return Boolean is
     (Compare (Args (1), Args (2)) > 0);
   function BI_Le (Args : Cell_Array) return Boolean is
     (Compare (Args (1), Args (2)) <= 0);
   function BI_Ge (Args : Cell_Array) return Boolean is
     (Compare (Args (1), Args (2)) >= 0);

   function BI_Compare (Args : Cell_Array) return Boolean is
      O : constant Cell := Deref (Args (1));
      R : constant Integer := Compare (Args (2), Args (3));
   begin
      if O.T /= Ref then
         if O.T /= Atm then
            Type_Error ("atom", O);
         elsif Name (O.Atom) not in "<" | "=" | ">" then
            Domain_Error ("order", O);
         end if;
      end if;
      return Unify (O, A (if R < 0 then "<" elsif R > 0 then ">" else "="));
   end BI_Compare;

   ---------------------------------------------------------------------
   --  Type checks
   ---------------------------------------------------------------------

   function BI_Var (Args : Cell_Array) return Boolean is
     (Deref (Args (1)).T = Ref);
   function BI_Nonvar (Args : Cell_Array) return Boolean is
     (Deref (Args (1)).T /= Ref);
   function BI_Atom (Args : Cell_Array) return Boolean is
     (Deref (Args (1)).T = Atm);
   function BI_Number (Args : Cell_Array) return Boolean is
     (Deref (Args (1)).T in Int | Flt);
   function BI_Integer (Args : Cell_Array) return Boolean is
     (Deref (Args (1)).T = Int);
   function BI_Float (Args : Cell_Array) return Boolean is
     (Deref (Args (1)).T = Flt);
   function BI_Atomic (Args : Cell_Array) return Boolean is
     (Deref (Args (1)).T in Atm | Int | Flt);
   function BI_Compound (Args : Cell_Array) return Boolean is
     (Deref (Args (1)).T = Str);
   function BI_Callable (Args : Cell_Array) return Boolean is
     (Deref (Args (1)).T in Atm | Str);
   function BI_Is_List (Args : Cell_Array) return Boolean is
     (List_Kind (Args (1)) = Proper);
   function BI_Ground (Args : Cell_Array) return Boolean is
     (Is_Ground (Args (1)));

   ---------------------------------------------------------------------
   --  Arithmetic
   ---------------------------------------------------------------------

   function BI_Is (Args : Cell_Array) return Boolean is
     (Unify (Args (1), Prolog.Arith.Eval (Args (2))));

   function Num_Cmp (Args : Cell_Array) return Integer is
     (Prolog.Arith.Compare_Values
        (Prolog.Arith.Eval (Args (1)), Prolog.Arith.Eval (Args (2))));

   function BI_Num_Eq (Args : Cell_Array) return Boolean is
     (Num_Cmp (Args) = 0);
   function BI_Num_Ne (Args : Cell_Array) return Boolean is
     (Num_Cmp (Args) /= 0);
   function BI_Num_Lt (Args : Cell_Array) return Boolean is
     (Num_Cmp (Args) < 0);
   function BI_Num_Gt (Args : Cell_Array) return Boolean is
     (Num_Cmp (Args) > 0);
   function BI_Num_Le (Args : Cell_Array) return Boolean is
     (Num_Cmp (Args) <= 0);
   function BI_Num_Ge (Args : Cell_Array) return Boolean is
     (Num_Cmp (Args) >= 0);

   function BI_Succ (Args : Cell_Array) return Boolean is
      X : constant Cell := Deref (Args (1));
   begin
      if X.T = Int then
         if X.Ival < 0 then
            Type_Error ("not_less_than_zero", X);
         end if;
         return Unify (Args (2), Mk_Int (X.Ival + 1));
      elsif X.T /= Ref then
         Type_Error ("integer", X);
      end if;
      declare
         Y : constant LLI := Need_Int (Args (2));
      begin
         if Y < 0 then
            Type_Error ("not_less_than_zero", Deref (Args (2)));
         end if;
         return Y > 0 and then Unify (X, Mk_Int (Y - 1));
      end;
   end BI_Succ;

   function BI_Plus (Args : Cell_Array) return Boolean is
      X : constant Cell := Deref (Args (1));
      Y : constant Cell := Deref (Args (2));
      Z : constant Cell := Deref (Args (3));
   begin
      if X.T = Int and then Y.T = Int then
         return Unify (Z, Mk_Int (X.Ival + Y.Ival));
      elsif X.T = Int and then Z.T = Int then
         return Unify (Y, Mk_Int (Z.Ival - X.Ival));
      elsif Y.T = Int and then Z.T = Int then
         return Unify (X, Mk_Int (Z.Ival - Y.Ival));
      end if;
      Instantiation;
   end BI_Plus;

   function BI_Between (Args : Cell_Array; State : in out LLI; Gen : Natural;
                        More : out Boolean) return Boolean is
      pragma Unreferenced (Gen);
      Low  : constant LLI := Need_Int (Args (1));
      H    : constant Cell := Need_Bound (Args (2));
      High : LLI;
      X    : constant Cell := Deref (Args (3));
   begin
      More := False;
      if H.T = Atm and then Name (H.Atom) in "inf" | "infinite" then
         High := LLI'Last;
      else
         High := Need_Int (H);
      end if;
      if X.T = Int then
         return X.Ival >= Low and then X.Ival <= High;
      elsif X.T /= Ref then
         Type_Error ("integer", X);
      end if;
      declare
         V : constant LLI := Low + State;
      begin
         if V > High then
            return False;
         end if;
         State := State + 1;
         More := V < High;
         return Unify (X, Mk_Int (V));
      end;
   end BI_Between;

   ---------------------------------------------------------------------
   --  Term construction
   ---------------------------------------------------------------------

   function BI_Functor (Args : Cell_Array) return Boolean is
      T : constant Cell := Deref (Args (1));
   begin
      if T.T /= Ref then
         if T.T = Str then
            return Unify (Args (2), Mk_Atom (Functor (T)))
              and then Unify (Args (3), Mk_Int (LLI (Arity (T))));
         end if;
         return Unify (Args (2), T) and then Unify (Args (3), Mk_Int (0));
      end if;
      declare
         N : constant Cell := Need_Bound (Args (2));
         K : constant LLI := Need_Int (Args (3));
      begin
         if K < 0 then
            Domain_Error ("not_less_than_zero", Deref (Args (3)));
         elsif K = 0 then
            if N.T = Str then
               Type_Error ("atomic", N);
            end if;
            return Unify (T, N);
         elsif N.T = Str then
            Type_Error ("atomic", N);
         elsif N.T /= Atm then
            Type_Error ("atom", N);
         end if;
         return Unify (T, New_Struct (N.Atom, Positive (K)));
      end;
   end BI_Functor;

   function BI_Arg (Args : Cell_Array; State : in out LLI; Gen : Natural;
                    More : out Boolean) return Boolean is
      pragma Unreferenced (Gen);
      N : constant Cell := Deref (Args (1));
      T : constant Cell := Need_Bound (Args (2));
   begin
      More := False;
      if T.T /= Str then
         Type_Error ("compound", T);
      end if;
      if N.T = Int then
         return N.Ival >= 1 and then N.Ival <= LLI (Arity (T))
           and then Unify (Args (3), Arg (T, Positive (N.Ival)));
      elsif N.T /= Ref then
         Type_Error ("integer", N);
      end if;
      declare
         I : constant LLI := State + 1;
      begin
         State := I;
         More := I < LLI (Arity (T));
         return Unify (N, Mk_Int (I)) and then Unify (Args (3), Arg (T, Positive (I)));
      end;
   end BI_Arg;

   function BI_Univ (Args : Cell_Array) return Boolean is
      T : constant Cell := Deref (Args (1));
   begin
      if T.T /= Ref then
         if T.T = Str then
            declare
               Items : Cell_Array (1 .. Arity (T) + 1);
            begin
               Items (1) := Mk_Atom (Functor (T));
               for I in 1 .. Arity (T) loop
                  Items (I + 1) := Arg (T, I);
               end loop;
               return Unify (Args (2), Mk_List (Items, Nil));
            end;
         end if;
         return Unify (Args (2), Mk_List ((1 => T), Nil));
      end if;
      declare
         L     : constant Cell := Deref (Args (2));
         Items : constant Cell_Array := Need_List (L);
      begin
         if Items'Length = 0 then
            Domain_Error ("non_empty_list", L);
         end if;
         if Items (1).T = Ref then
            Instantiation;
         end if;
         if Items'Length = 1 then
            if Items (1).T = Str then
               Type_Error ("atomic", Items (1));
            end if;
            return Unify (T, Items (1));
         end if;
         if Items (1).T /= Atm then
            Type_Error ((if Items (1).T = Str then "atomic" else "atom"),
                        Items (1));
         end if;
         return Unify (T, Mk_Struct (Items (1).Atom, Items (2 .. Items'Last)));
      end;
   end BI_Univ;

   function BI_Copy_Term (Args : Cell_Array) return Boolean is
     (Unify (Args (2), Copy (Args (1))));

   procedure Collect_Vars (T : Cell; Into : in out Unbounded_String;
                           Seen : in out Cell_Array; Count : in out Natural) is
      X : constant Cell := Deref (T);
   begin
      case X.T is
         when Ref =>
            for I in 1 .. Count loop
               if Seen (I).Addr = X.Addr then
                  return;
               end if;
            end loop;
            if Count < Seen'Last then
               Count := Count + 1;
               Seen (Count) := X;
            end if;
         when Str =>
            for I in 1 .. Arity (X) loop
               Collect_Vars (Arg (X, I), Into, Seen, Count);
            end loop;
         when others =>
            null;
      end case;
   end Collect_Vars;

   function Count_Cells (T : Cell) return Natural is
      X : constant Cell := Deref (T);
      N : Natural := 1;
   begin
      if X.T = Str then
         for I in 1 .. Arity (X) loop
            N := N + Count_Cells (Arg (X, I));
         end loop;
      end if;
      return N;
   end Count_Cells;

   function BI_Term_Variables (Args : Cell_Array) return Boolean is
      Seen  : Cell_Array (1 .. Count_Cells (Args (1)));
      Count : Natural := 0;
      Dummy : Unbounded_String;
   begin
      Collect_Vars (Args (1), Dummy, Seen, Count);
      return Unify (Args (2), Mk_List (Seen (1 .. Count), Nil));
   end BI_Term_Variables;

   ---------------------------------------------------------------------
   --  Atoms and text
   ---------------------------------------------------------------------

   function BI_Atom_Codes_Like (Args : Cell_Array; Chars : Boolean)
     return Boolean is
      X : constant Cell := Deref (Args (1));
   begin
      if X.T /= Ref then
         if X.T = Str then
            Type_Error ("atom", X);
         end if;
         return Unify (Args (2), To_Codes (Text_Of_Atomic (X), Chars));
      end if;
      return Unify (X, Mk_Atom (Intern (From_Codes (Args (2)))));
   end BI_Atom_Codes_Like;

   function BI_Atom_Codes (Args : Cell_Array) return Boolean is
     (BI_Atom_Codes_Like (Args, False));
   function BI_Atom_Chars (Args : Cell_Array) return Boolean is
     (BI_Atom_Codes_Like (Args, True));

   function BI_Number_Codes_Like (Args : Cell_Array; Chars : Boolean)
     return Boolean is
      X : constant Cell := Deref (Args (1));
      L : constant Cell := Deref (Args (2));
   begin
      if X.T /= Ref and then X.T not in Int | Flt then
         Type_Error ("number", X);
      end if;
      if List_Kind (L) = Proper and then Is_Ground (L) then
         return Unify (X, Parse_Number (From_Codes (L)));
      elsif X.T = Ref then
         Instantiation;
      end if;
      return Unify (L, To_Codes (Text_Of_Atomic (X), Chars));
   end BI_Number_Codes_Like;

   function BI_Number_Codes (Args : Cell_Array) return Boolean is
     (BI_Number_Codes_Like (Args, False));
   function BI_Number_Chars (Args : Cell_Array) return Boolean is
     (BI_Number_Codes_Like (Args, True));

   function BI_Atom_Number (Args : Cell_Array) return Boolean is
      X : constant Cell := Deref (Args (1));
   begin
      if X.T = Ref then
         declare
            N : constant Cell := Need_Bound (Args (2));
         begin
            if N.T not in Int | Flt then
               Type_Error ("number", N);
            end if;
            return Unify (X, Mk_Atom (Intern (Text_Of_Atomic (N))));
         end;
      end if;
      declare
         S : constant String := Name (Need_Atom (X));
         N : Cell;
      begin
         N := Parse_Number (S);
         return Unify (Args (2), N);
      exception
         when Thrown =>
            declare
               Ignore : constant Cell := Take_Ball;
            begin
               return False;
            end;
      end;
   end BI_Atom_Number;

   function BI_Char_Code (Args : Cell_Array) return Boolean is
      C : constant Cell := Deref (Args (1));
   begin
      if C.T = Atm then
         declare
            S   : constant String := Name (C.Atom);
            Pos : Positive := S'First;
            V   : Natural;
         begin
            if Prolog.Text.Length (S) /= 1 then
               Type_Error ("character", C);
            end if;
            Prolog.Text.Decode (S, Pos, V);
            return Unify (Args (2), Mk_Int (LLI (V)));
         end;
      elsif C.T /= Ref then
         Type_Error ("character", C);
      end if;
      declare
         V : constant LLI := Need_Int (Args (2));
      begin
         if V < 0 or else V > Prolog.Text.Max_Code then
            Representation_Error ("character_code");
         end if;
         return Unify (C, Mk_Atom (Intern (Prolog.Text.Encode (Natural (V)))));
      end;
   end BI_Char_Code;

   function BI_Atom_Length (Args : Cell_Array) return Boolean is
      X : constant Cell := Need_Bound (Args (1));
      L : constant Cell := Deref (Args (2));
   begin
      if X.T = Str then
         Type_Error ("atom", X);
      end if;
      if L.T /= Ref then
         if L.T /= Int then
            Type_Error ("integer", L);
         elsif L.Ival < 0 then
            Domain_Error ("not_less_than_zero", L);
         end if;
      end if;
      return Unify (L, Mk_Int (LLI (Prolog.Text.Length (Text_Of_Atomic (X)))));
   end BI_Atom_Length;

   function Case_Map (Args : Cell_Array; Upper : Boolean) return Boolean is
      S : String := Name (Need_Atom (Args (1)));
   begin
      for C of S loop
         if Upper and then C in 'a' .. 'z' then
            C := Character'Val (Character'Pos (C) - 32);
         elsif not Upper and then C in 'A' .. 'Z' then
            C := Character'Val (Character'Pos (C) + 32);
         end if;
      end loop;
      return Unify (Args (2), Mk_Atom (Intern (S)));
   end Case_Map;

   function BI_Upcase (Args : Cell_Array) return Boolean is
     (Case_Map (Args, True));
   function BI_Downcase (Args : Cell_Array) return Boolean is
     (Case_Map (Args, False));

   --  Code-point offsets of S, so sub_atom/5 can slice by character.
   type Offsets is array (Natural range <>) of Positive;

   function Code_Offsets (S : String) return Offsets is
      N      : constant Natural := Prolog.Text.Length (S);
      Result : Offsets (0 .. N);
      Pos    : Positive := S'First;
      Code   : Natural;
   begin
      for I in 0 .. N - 1 loop
         Result (I) := Pos;
         Prolog.Text.Decode (S, Pos, Code);
      end loop;
      Result (N) := Pos;
      return Result;
   end Code_Offsets;

   --  atom_concat(A, B, C): State is the split point when A and B are
   --  both unbound.
   function BI_Atom_Concat (Args : Cell_Array; State : in out LLI;
                            Gen : Natural; More : out Boolean) return Boolean is
      pragma Unreferenced (Gen);
      X : constant Cell := Deref (Args (1));
      Y : constant Cell := Deref (Args (2));
   begin
      More := False;
      if X.T /= Ref and then Y.T /= Ref then
         return Unify (Args (3), Mk_Atom (Intern (Text_Of_Atomic (X)
                                                  & Text_Of_Atomic (Y))));
      end if;
      declare
         Z   : constant Cell := Need_Bound (Args (3));
         S   : constant String := Text_Of_Atomic (Z);
         Off : constant Offsets := Code_Offsets (S);
         N   : constant Natural := Off'Last;
         I   : constant Natural := Natural (State);
      begin
         if I > N then
            return False;
         end if;
         State := State + 1;
         More := I < N;
         return Unify (X, Mk_Atom (Intern (S (S'First .. Off (I) - 1))))
           and then Unify (Y, Mk_Atom (Intern (S (Off (I) .. S'Last))));
      end;
   end BI_Atom_Concat;

   --  sub_atom(Atom, Before, Length, After, Sub). State enumerates
   --  (Before, Length) pairs in order.
   function BI_Sub_Atom (Args : Cell_Array; State : in out LLI;
                         Gen : Natural; More : out Boolean) return Boolean is
      pragma Unreferenced (Gen);
      S    : constant String := Text_Of_Atomic (Need_Bound (Args (1)));
      Off  : constant Offsets := Code_Offsets (S);
      N    : constant LLI := LLI (Off'Last);
      Mark : constant Natural := Trail_Top;
   begin
      More := False;
      loop
         declare
            B : constant LLI := State / (N + 1);
            L : constant LLI := State mod (N + 1);
         begin
            exit when B > N;
            State := State + 1;
            if B + L <= N then
               declare
                  Sub : constant String :=
                    S (Off (Natural (B)) .. Off (Natural (B + L)) - 1);
               begin
                  if Unify (Args (2), Mk_Int (B))
                    and then Unify (Args (3), Mk_Int (L))
                    and then Unify (Args (4), Mk_Int (N - B - L))
                    and then Unify (Args (5), Mk_Atom (Intern (Sub)))
                  then
                     More := State <= (N + 1) * (N + 1) - 1;
                     return True;
                  end if;
                  Undo_To (Mark);
               end;
            end if;
         end;
      end loop;
      return False;
   end BI_Sub_Atom;

   function BI_Atomic_List_Concat_2 (Args : Cell_Array) return Boolean is
      R : Unbounded_String;
   begin
      for X of Need_List (Args (1)) loop
         if X.T = Ref then
            Instantiation;
         end if;
         Append (R, Text_Of_Atomic (X));
      end loop;
      return Unify (Args (2), Mk_Atom (Intern (To_String (R))));
   end BI_Atomic_List_Concat_2;

   function BI_Atomic_List_Concat_3 (Args : Cell_Array) return Boolean is
      Sep : constant String := Text_Of_Atomic (Need_Bound (Args (2)));
      L   : constant Cell := Deref (Args (1));
   begin
      if List_Kind (L) = Proper and then Is_Ground (L) then
         declare
            R     : Unbounded_String;
            First : Boolean := True;
         begin
            for X of List_Items (L) loop
               if not First then
                  Append (R, Sep);
               end if;
               First := False;
               Append (R, Text_Of_Atomic (X));
            end loop;
            return Unify (Args (3), Mk_Atom (Intern (To_String (R))));
         end;
      end if;
      --  Split mode.
      if Sep = "" then
         Domain_Error ("non_empty_atom", Deref (Args (2)));
      end if;
      declare
         Whole : constant String := Text_Of_Atomic (Need_Bound (Args (3)));
         Parts : Cell_Array (1 .. Whole'Length + 1);
         Count : Natural := 0;
         Start : Positive := Whole'First;
         I     : Natural;
      begin
         loop
            I := Ada.Strings.Fixed.Index (Whole (Start .. Whole'Last), Sep);
            Count := Count + 1;
            if I = 0 then
               Parts (Count) := Mk_Atom (Intern (Whole (Start .. Whole'Last)));
               exit;
            end if;
            Parts (Count) := Mk_Atom (Intern (Whole (Start .. I - 1)));
            Start := I + Sep'Length;
         end loop;
         return Unify (L, Mk_List (Parts (1 .. Count), Nil));
      end;
   end BI_Atomic_List_Concat_3;

   function BI_Term_To_Atom (Args : Cell_Array) return Boolean is
      T : constant Cell := Deref (Args (1));
   begin
      if T.T = Ref then
         declare
            Text   : constant String := Name (Need_Atom (Args (2)));
            Parsed : Cell;
         begin
            begin
               Parsed := Prolog.Reader.Parse_Text (Text);
            exception
               when Syntax_Error =>
                  Throw (Mk_Pair (Known.Error,
                         Mk_Struct (Intern ("syntax_error"),
                                    (1 => A (Prolog.Reader.Last_Error))),
                         New_Var));
            end;
            return Unify (T, Parsed);
         end;
      end if;
      return Unify (Args (2), Mk_Atom (Intern (Prolog.Writer.Image
                                         (T, (Quoted => True, others => <>)))));
   end BI_Term_To_Atom;

   ---------------------------------------------------------------------
   --  Lists
   ---------------------------------------------------------------------

   --  length/2. State counts the length tried when both are open.
   function BI_Length (Args : Cell_Array; State : in out LLI; Gen : Natural;
                       More : out Boolean) return Boolean is
      pragma Unreferenced (Gen);
      L : constant Cell := Deref (Args (1));
      N : constant Cell := Deref (Args (2));
   begin
      More := False;
      if N.T /= Ref and then N.T /= Int then
         Type_Error ("integer", N);
      end if;
      if N.T = Int and then N.Ival < 0 then
         Domain_Error ("not_less_than_zero", N);
      end if;
      case List_Kind (L) is
         when Proper =>
            return Unify (N, Mk_Int (LLI (List_Length (L))));
         when Not_List =>
            return False;
         when Partial =>
            null;
      end case;
      --  Walk to the open tail.
      declare
         Prefix : constant Natural := List_Length (L);
         Tail   : Cell := L;
      begin
         while Is_Struct (Tail, Known.Dot, 2) loop
            Tail := Deref (Arg (Tail, 2));
         end loop;
         if N.T = Int then
            if N.Ival < LLI (Prefix) then
               return False;
            end if;
            declare
               Fresh : Cell_Array (1 .. Natural (N.Ival) - Prefix);
            begin
               for I in Fresh'Range loop
                  Fresh (I) := New_Var;
               end loop;
               return Unify (Tail, Mk_List (Fresh, Nil));
            end;
         end if;
         declare
            Extra : constant Natural := Natural (State);
            Fresh : Cell_Array (1 .. Extra);
         begin
            for I in Fresh'Range loop
               Fresh (I) := New_Var;
            end loop;
            State := State + 1;
            More := True;
            return Unify (Tail, Mk_List (Fresh, Nil))
              and then Unify (N, Mk_Int (LLI (Prefix + Extra)));
         end;
      end;
   end BI_Length;

   --  Stable merge sort; Key_Arg 0 compares whole elements.
   procedure Merge_Sort (Items : in out Cell_Array; Key_Arg : Natural;
                         Descending : Boolean) is
      function Key (C : Cell) return Cell is
        (if Key_Arg = 0 then C else Arg (Deref (C), Key_Arg));

      function Before (X, Y : Cell) return Boolean is
         R : constant Integer := Compare (Key (X), Key (Y));
      begin
         return (if Descending then R >= 0 else R <= 0);
      end Before;

      procedure Sort (Lo, Hi : Integer) is
      begin
         if Hi - Lo < 1 then
            return;
         end if;
         declare
            Mid : constant Integer := (Lo + Hi) / 2;
            Tmp : Cell_Array (Lo .. Hi);
            I   : Integer := Lo;
            J   : Integer := Mid + 1;
            K   : Integer := Lo;
         begin
            Sort (Lo, Mid);
            Sort (Mid + 1, Hi);
            while I <= Mid and then J <= Hi loop
               if Before (Items (I), Items (J)) then
                  Tmp (K) := Items (I);
                  I := I + 1;
               else
                  Tmp (K) := Items (J);
                  J := J + 1;
               end if;
               K := K + 1;
            end loop;
            while I <= Mid loop
               Tmp (K) := Items (I);
               I := I + 1;
               K := K + 1;
            end loop;
            while J <= Hi loop
               Tmp (K) := Items (J);
               J := J + 1;
               K := K + 1;
            end loop;
            Items (Lo .. Hi) := Tmp;
         end;
      end Sort;
   begin
      Sort (Items'First, Items'Last);
   end Merge_Sort;

   function Dedupe (Items : Cell_Array; Key_Arg : Natural) return Cell_Array is
      Result : Cell_Array (Items'Range);
      N      : Natural := 0;
   begin
      for X of Items loop
         if N = 0
           or else Compare
             ((if Key_Arg = 0 then Result (Result'First + N - 1)
               else Arg (Deref (Result (Result'First + N - 1)), Key_Arg)),
              (if Key_Arg = 0 then X else Arg (Deref (X), Key_Arg))) /= 0
         then
            Result (Result'First + N) := X;
            N := N + 1;
         end if;
      end loop;
      return Result (Result'First .. Result'First + N - 1);
   end Dedupe;

   function Check_Sorted_Output (C : Cell) return Boolean is
      X : constant Cell := Deref (C);
   begin
      if List_Kind (X) = Not_List then
         Type_Error ("list", X);
      end if;
      return True;
   end Check_Sorted_Output;

   function BI_Msort (Args : Cell_Array) return Boolean is
      Items : Cell_Array := Need_List (Args (1));
   begin
      Merge_Sort (Items, 0, False);
      return Unify (Args (2), Mk_List (Items, Nil));
   end BI_Msort;

   function BI_Sort (Args : Cell_Array) return Boolean is
      Items : Cell_Array := Need_List (Args (1));
   begin
      if not Check_Sorted_Output (Args (2)) then
         return False;
      end if;
      Merge_Sort (Items, 0, False);
      return Unify (Args (2), Mk_List (Dedupe (Items, 0), Nil));
   end BI_Sort;

   function BI_Keysort (Args : Cell_Array) return Boolean is
      Items : Cell_Array := Need_List (Args (1));
   begin
      for X of Items loop
         if X.T = Ref then
            Instantiation;
         elsif not Is_Struct (X, Known.Minus, 2) then
            Type_Error ("pair", X);
         end if;
      end loop;
      Merge_Sort (Items, 1, False);
      return Unify (Args (2), Mk_List (Items, Nil));
   end BI_Keysort;

   function BI_Sort_4 (Args : Cell_Array) return Boolean is
      K     : constant LLI := Need_Int (Args (1));
      Order : constant String := Name (Need_Atom (Args (2)));
      Items : Cell_Array := Need_List (Args (3));
   begin
      if K < 0 then
         Domain_Error ("not_less_than_zero", Deref (Args (1)));
      end if;
      if Order not in "@<" | "@=<" | "@>" | "@>=" then
         Domain_Error ("order", Deref (Args (2)));
      end if;
      if K > 0 then
         for X of Items loop
            if X.T /= Str or else LLI (Arity (X)) < K then
               Type_Error ("compound", X);
            end if;
         end loop;
      end if;
      Merge_Sort (Items, Natural (K), Order in "@>" | "@>=");
      if Order in "@<" | "@>" then
         return Unify (Args (4), Mk_List (Dedupe (Items, Natural (K)), Nil));
      end if;
      return Unify (Args (4), Mk_List (Items, Nil));
   end BI_Sort_4;

   ---------------------------------------------------------------------
   --  Output
   ---------------------------------------------------------------------

   To_Error : Boolean := False;

   --  Prolog output is written as raw bytes. Text_IO.Put would count
   --  columns, miss the line ends inside S, and add a line terminator of
   --  its own at exit.
   procedure Put (S : String) is
      use Ada.Text_IO;
   begin
      String'Write
        (Text_Streams.Stream (if To_Error then Standard_Error
                              else Standard_Output), S);
   end Put;

   procedure Select_Stream (C : Cell) is
      X : constant Cell := Need_Bound (C);
   begin
      if X.T /= Atm then
         Domain_Error ("stream_or_alias", X);
      elsif Name (X.Atom) = "user_error" then
         To_Error := True;
      elsif Name (X.Atom) in "user_output" | "user" then
         To_Error := False;
      else
         Existence_Error ("stream", X);
      end if;
   end Select_Stream;

   function Write_With (T : Cell; Opt : Prolog.Writer.Options) return Boolean is
   begin
      Put (Prolog.Writer.Image (T, Opt));
      To_Error := False;
      return True;
   end Write_With;

   Plain  : constant Prolog.Writer.Options := (others => <>);
   Quoted : constant Prolog.Writer.Options := (Quoted => True, others => <>);
   Canon  : constant Prolog.Writer.Options :=
     (Quoted => True, Ignore_Ops => True, Number_Vars => False);

   function BI_Write (Args : Cell_Array) return Boolean is
     (Write_With (Args (1), Plain));
   function BI_Print (Args : Cell_Array) return Boolean is
     (Write_With (Args (1), Quoted));
   function BI_Writeq (Args : Cell_Array) return Boolean is
     (Write_With (Args (1), Quoted));
   function BI_Write_Canonical (Args : Cell_Array) return Boolean is
     (Write_With (Args (1), Canon));

   function BI_Write_2 (Args : Cell_Array) return Boolean is
   begin
      Select_Stream (Args (1));
      return Write_With (Args (2), Plain);
   end BI_Write_2;

   function BI_Writeq_2 (Args : Cell_Array) return Boolean is
   begin
      Select_Stream (Args (1));
      return Write_With (Args (2), Quoted);
   end BI_Writeq_2;

   function Term_Options (L : Cell) return Prolog.Writer.Options is
      O : Prolog.Writer.Options := (Number_Vars => False, others => <>);
   begin
      for X of Need_List (L) loop
         if X.T = Ref then
            Instantiation;
         elsif X.T = Str and then Arity (X) = 1 then
            declare
               V   : constant Boolean :=
                 Is_Atom (Deref (Arg (X, 1)), Known.True_A);
               Key : constant String := Name (Functor (X));
            begin
               if Key = "quoted" then
                  O.Quoted := V;
               elsif Key = "ignore_ops" then
                  O.Ignore_Ops := V;
               elsif Key = "numbervars" then
                  O.Number_Vars := V;
               end if;
            end;
         else
            Domain_Error ("write_option", X);
         end if;
      end loop;
      return O;
   end Term_Options;

   function BI_Write_Term (Args : Cell_Array) return Boolean is
     (Write_With (Args (1), Term_Options (Args (2))));

   function BI_Write_Term_3 (Args : Cell_Array) return Boolean is
   begin
      Select_Stream (Args (1));
      return Write_With (Args (2), Term_Options (Args (3)));
   end BI_Write_Term_3;

   function BI_Nl (Args : Cell_Array) return Boolean is
   begin
      if Args'Length = 1 then
         Select_Stream (Args (1));
      end if;
      Put ((1 => ASCII.LF));
      To_Error := False;
      return True;
   end BI_Nl;

   function BI_Tab (Args : Cell_Array) return Boolean is
      N : constant Cell := Prolog.Arith.Eval (Args (1));
   begin
      if N.T /= Int then
         Type_Error ("integer", N);
      end if;
      Put ((1 .. Natural'Max (0, Integer (N.Ival)) => ' '));
      return True;
   end BI_Tab;

   function BI_Put_Char (Args : Cell_Array) return Boolean is
      C : constant Atom_Id := Need_Atom (Args (1));
   begin
      if Prolog.Text.Length (Name (C)) /= 1 then
         Type_Error ("character", Mk_Atom (C));
      end if;
      Put (Name (C));
      return True;
   end BI_Put_Char;

   function BI_Flush (Args : Cell_Array) return Boolean is
      pragma Unreferenced (Args);
   begin
      Ada.Text_IO.Flush;
      return True;
   end BI_Flush;

   --  format/1, format/2: the common directives.
   function Format (Fmt_T : Cell; Args_T : Cell) return Boolean is
      Fmt_C : constant Cell := Need_Bound (Fmt_T);
      Fmt   : constant String :=
        (if Fmt_C.T = Atm then Name (Fmt_C.Atom) else From_Codes (Fmt_C));
      A_Raw : constant Cell := Deref (Args_T);
      Items : constant Cell_Array :=
        (if List_Kind (A_Raw) = Proper then List_Items (A_Raw)
         else (1 => A_Raw));
      Next  : Positive := Items'First;
      I     : Positive := Fmt'First;
      Out_S : Unbounded_String;

      function Take return Cell is
      begin
         if Next > Items'Last then
            Throw (Mk_Pair (Known.Error,
                   Mk_Pair (Intern ("format"),
                            A ("not enough arguments"), Nil), New_Var));
         end if;
         Next := Next + 1;
         return Items (Next - 1);
      end Take;
   begin
      while I <= Fmt'Last loop
         if Fmt (I) = '~' and then I < Fmt'Last then
            I := I + 1;
            declare
               Num : Integer := -1;
            begin
               while I < Fmt'Last and then Fmt (I) in '0' .. '9' loop
                  Num := (if Num < 0 then 0 else Num * 10)
                    + Character'Pos (Fmt (I)) - Character'Pos ('0');
                  I := I + 1;
               end loop;
               if Fmt (I) = '*' then
                  Num := Integer (Need_Int (Take));
                  I := I + 1;
               end if;
               case Fmt (I) is
                  when 'w' => Append (Out_S, Prolog.Writer.Image (Take, Plain));
                  when 'p' | 'q' =>
                     Append (Out_S, Prolog.Writer.Image (Take, Quoted));
                  when 'a' =>
                     Append (Out_S, Text_Of_Atomic (Need_Bound (Take)));
                  when 'd' =>
                     declare
                        V : constant LLI := Need_Int (Take);
                        S : constant String := Trim (V'Image);
                     begin
                        if Num > 0 and then S'Length > Num then
                           Append (Out_S, S (S'First .. S'Last - Num) & "."
                                   & S (S'Last - Num + 1 .. S'Last));
                        else
                           Append (Out_S, S);
                        end if;
                     end;
                  when 's' => Append (Out_S, From_Codes (Take));
                  when 'e' | 'f' | 'g' =>
                     declare
                        V : constant Cell := Prolog.Arith.Eval (Take);
                        F : constant Long_Float :=
                          (if V.T = Int then Long_Float (V.Ival) else V.Fval);
                        Buf : String (1 .. 64);
                     begin
                        if Fmt (I) = 'f' then
                           Ada.Long_Float_Text_IO.Put
                             (Buf, F, (if Num < 0 then 6 else Num), 0);
                        else
                           Ada.Long_Float_Text_IO.Put
                             (Buf, F, (if Num < 0 then 6 else Num), 3);
                        end if;
                        Append (Out_S, Trim (Buf));
                     end;
                  when 'n' =>
                     for K in 1 .. Integer'Max (1, Num) loop
                        Append (Out_S, ASCII.LF);
                     end loop;
                  when 'c' =>
                     declare
                        V : constant LLI := Need_Int (Take);
                     begin
                        for K in 1 .. Integer'Max (1, Num) loop
                           Append (Out_S, Prolog.Text.Encode (Natural (V)));
                        end loop;
                     end;
                  when '~' => Append (Out_S, '~');
                  when 'i' => declare
                        Ignore : constant Cell := Take;
                     begin
                        null;
                     end;
                  when 't' | '|' | '+' => null;   --  column stops: ignored
                  when others =>
                     Throw (Mk_Pair (Known.Error,
                            Mk_Pair (Intern ("format"),
                                     A ("unknown directive"), Nil), New_Var));
               end case;
            end;
         else
            Append (Out_S, Fmt (I));
         end if;
         I := I + 1;
      end loop;
      Put (To_String (Out_S));
      To_Error := False;
      return True;
   end Format;

   function BI_Format_1 (Args : Cell_Array) return Boolean is
     (Format (Args (1), Nil));
   function BI_Format_2 (Args : Cell_Array) return Boolean is
     (Format (Args (1), Args (2)));
   function BI_Format_3 (Args : Cell_Array) return Boolean is
   begin
      Select_Stream (Args (1));
      return Format (Args (2), Args (3));
   end BI_Format_3;

   ---------------------------------------------------------------------
   --  Input: read/1 reads one term from standard input.
   ---------------------------------------------------------------------

   function BI_Read (Args : Cell_Array) return Boolean is
      Buffer : Unbounded_String;
   begin
      loop
         if Ada.Text_IO.End_Of_File then
            if Trim (To_String (Buffer)) = "" then
               return Unify (Args (1), Mk_Atom (Known.End_Of_File));
            end if;
            exit;
         end if;
         Append (Buffer, Ada.Text_IO.Get_Line);
         Append (Buffer, ASCII.LF);
         declare
            S : constant String := Trim (To_String (Buffer));
         begin
            exit when S'Length > 0 and then S (S'Last) = '.';
         end;
      end loop;
      declare
         Src : Prolog.Reader.Source;
         R   : Prolog.Reader.Read_Result;
      begin
         Prolog.Reader.Open (Src, To_String (Buffer) & " ", "user_input");
         R := Prolog.Reader.Read (Src);
         return Unify (Args (1), R.Term);
      exception
         when Syntax_Error =>
            Throw (Mk_Pair (Known.Error,
                   Mk_Struct (Intern ("syntax_error"),
                              (1 => A (Prolog.Reader.Last_Error))), New_Var));
      end;
   end BI_Read;

   ---------------------------------------------------------------------
   --  Operators and flags
   ---------------------------------------------------------------------

   function BI_Op (Args : Cell_Array) return Boolean is
      P    : constant LLI := Need_Int (Args (1));
      Kind : constant String := Name (Need_Atom (Args (2)));
      T    : Prolog.Ops.Op_Type;

      procedure Define_One (C : Cell) is
         X : constant Cell := Need_Bound (C);
      begin
         if X.T /= Atm then
            Type_Error ("atom", X);
         elsif X.Atom = Known.Comma then
            Permission_Error ("modify", "operator", X);
         end if;
         Prolog.Ops.Define (X.Atom, Natural (P), T);
      end Define_One;
   begin
      if P < 0 or else P > 1200 then
         Domain_Error ("operator_priority", Deref (Args (1)));
      end if;
      begin
         T := Prolog.Ops.Op_Type'Value (Kind);
      exception
         when Constraint_Error =>
            Domain_Error ("operator_specifier", Deref (Args (2)));
      end;
      declare
         Names : constant Cell := Deref (Args (3));
      begin
         if List_Kind (Names) = Proper and then not Is_Atom (Names, Known.Nil)
         then
            for X of List_Items (Names) loop
               Define_One (X);
            end loop;
         else
            Define_One (Names);
         end if;
      end;
      return True;
   end BI_Op;

   function BI_Current_Op (Args : Cell_Array; State : in out LLI;
                           Gen : Natural; More : out Boolean) return Boolean is
      pragma Unreferenced (Gen);
      Ops  : constant Prolog.Ops.Op_List := Prolog.Ops.All_Ops;
      Mark : constant Natural := Trail_Top;
      I    : Natural := Natural (State) + 1;
   begin
      More := False;
      while I <= Ops'Last loop
         declare
            Kind : String := Prolog.Ops.Op_Type'Image (Ops (I).Kind);
         begin
            for C of Kind loop
               C := Character'Val (Character'Pos (C) + 32);
            end loop;
            if Unify (Args (1), Mk_Int (LLI (Ops (I).Priority)))
              and then Unify (Args (2), A (Kind))
              and then Unify (Args (3), Mk_Atom (Ops (I).Name))
            then
               State := LLI (I);
               More := I < Ops'Last;
               return True;
            end if;
            Undo_To (Mark);
         end;
         I := I + 1;
      end loop;
      return False;
   end BI_Current_Op;

   function BI_Set_Flag (Args : Cell_Array) return Boolean is
      Flag  : constant String := Name (Need_Atom (Args (1)));
      Value : constant Cell := Need_Bound (Args (2));
   begin
      if Flag = "double_quotes" then
         declare
            V : constant String := Name (Need_Atom (Value));
         begin
            if V = "codes" then
               Prolog.Reader.Double_Quotes := Prolog.Reader.As_Codes;
            elsif V = "chars" then
               Prolog.Reader.Double_Quotes := Prolog.Reader.As_Chars;
            elsif V = "atom" then
               Prolog.Reader.Double_Quotes := Prolog.Reader.As_Atom;
            else
               Domain_Error ("flag_value",
                             Mk_Pair (Known.Plus, Deref (Args (1)), Value));
            end if;
         end;
      elsif Flag = "unknown" then
         declare
            V : constant String := Name (Need_Atom (Value));
         begin
            if V = "error" then
               Unknown_Error := True;
            elsif V in "fail" | "warning" then
               Unknown_Error := False;
            else
               Domain_Error ("flag_value",
                             Mk_Pair (Known.Plus, Deref (Args (1)), Value));
            end if;
         end;
      elsif Flag in "bounded" | "max_integer" | "min_integer"
                  | "integer_rounding_function" | "max_arity"
      then
         Permission_Error ("modify", "flag", Deref (Args (1)));
      else
         Domain_Error ("prolog_flag", Deref (Args (1)));
      end if;
      return True;
   end BI_Set_Flag;

   function BI_Current_Flag (Args : Cell_Array) return Boolean is
      Flag : constant String := Name (Need_Atom (Args (1)));
   begin
      if Flag = "bounded" then
         return Unify (Args (2), A ("true"));
      elsif Flag = "max_integer" then
         return Unify (Args (2), Mk_Int (LLI'Last));
      elsif Flag = "min_integer" then
         return Unify (Args (2), Mk_Int (LLI'First));
      elsif Flag = "double_quotes" then
         return Unify (Args (2), A
           (case Prolog.Reader.Double_Quotes is
               when Prolog.Reader.As_Codes => "codes",
               when Prolog.Reader.As_Chars => "chars",
               when Prolog.Reader.As_Atom => "atom"));
      elsif Flag = "unknown" then
         return Unify (Args (2), A (if Unknown_Error then "error" else "fail"));
      elsif Flag = "integer_rounding_function" then
         return Unify (Args (2), A ("toward_zero"));
      end if;
      return False;
   end BI_Current_Flag;

   ---------------------------------------------------------------------
   --  Global variables: nb_setval/2 and nb_getval/2.
   ---------------------------------------------------------------------

   type Stored_Access is access Stored;
   package Global_Maps is new Ada.Containers.Indefinite_Hashed_Maps
     (String, Stored_Access, Ada.Strings.Hash, "=");
   Globals : Global_Maps.Map;

   function BI_Nb_Setval (Args : Cell_Array) return Boolean is
      Key : constant String := Name (Need_Atom (Args (1)));
   begin
      if Globals.Contains (Key) then
         Free (Globals (Key).all);
         Globals (Key).all := Store (Args (2));
      else
         Globals.Insert (Key, new Stored'(Store (Args (2))));
      end if;
      return True;
   end BI_Nb_Setval;

   function BI_Nb_Getval (Args : Cell_Array) return Boolean is
      Key : constant String := Name (Need_Atom (Args (1)));
   begin
      if not Globals.Contains (Key) then
         Existence_Error ("variable", Deref (Args (1)));
      end if;
      return Unify (Args (2), Load (Globals (Key).all));
   end BI_Nb_Getval;

   ---------------------------------------------------------------------

   procedure Install is
   begin
      Register ("=", 2, BI_Unify'Access);
      Register ("\=", 2, BI_Not_Unify'Access);
      Register ("==", 2, BI_Eq'Access);
      Register ("\==", 2, BI_Neq'Access);
      Register ("@<", 2, BI_Lt'Access);
      Register ("@>", 2, BI_Gt'Access);
      Register ("@=<", 2, BI_Le'Access);
      Register ("@>=", 2, BI_Ge'Access);
      Register ("compare", 3, BI_Compare'Access);

      Register ("var", 1, BI_Var'Access);
      Register ("nonvar", 1, BI_Nonvar'Access);
      Register ("atom", 1, BI_Atom'Access);
      Register ("number", 1, BI_Number'Access);
      Register ("integer", 1, BI_Integer'Access);
      Register ("float", 1, BI_Float'Access);
      Register ("atomic", 1, BI_Atomic'Access);
      Register ("compound", 1, BI_Compound'Access);
      Register ("callable", 1, BI_Callable'Access);
      Register ("is_list", 1, BI_Is_List'Access);
      Register ("ground", 1, BI_Ground'Access);

      Register ("is", 2, BI_Is'Access);
      Register ("=:=", 2, BI_Num_Eq'Access);
      Register ("=\=", 2, BI_Num_Ne'Access);
      Register ("<", 2, BI_Num_Lt'Access);
      Register (">", 2, BI_Num_Gt'Access);
      Register ("=<", 2, BI_Num_Le'Access);
      Register (">=", 2, BI_Num_Ge'Access);
      Register ("succ", 2, BI_Succ'Access);
      Register ("plus", 3, BI_Plus'Access);
      Register ("between", 3, BI_Between'Access);

      Register ("functor", 3, BI_Functor'Access);
      Register ("arg", 3, BI_Arg'Access);
      Register ("=..", 2, BI_Univ'Access);
      Register ("copy_term", 2, BI_Copy_Term'Access);
      Register ("term_variables", 2, BI_Term_Variables'Access);

      Register ("atom_codes", 2, BI_Atom_Codes'Access);
      Register ("atom_chars", 2, BI_Atom_Chars'Access);
      Register ("number_codes", 2, BI_Number_Codes'Access);
      Register ("number_chars", 2, BI_Number_Chars'Access);
      Register ("atom_number", 2, BI_Atom_Number'Access);
      Register ("char_code", 2, BI_Char_Code'Access);
      Register ("atom_length", 2, BI_Atom_Length'Access);
      Register ("upcase_atom", 2, BI_Upcase'Access);
      Register ("downcase_atom", 2, BI_Downcase'Access);
      Register ("atom_concat", 3, BI_Atom_Concat'Access);
      Register ("sub_atom", 5, BI_Sub_Atom'Access);
      Register ("atomic_list_concat", 2, BI_Atomic_List_Concat_2'Access);
      Register ("atomic_list_concat", 3, BI_Atomic_List_Concat_3'Access);
      Register ("term_to_atom", 2, BI_Term_To_Atom'Access);

      Register ("length", 2, BI_Length'Access);
      Register ("msort", 2, BI_Msort'Access);
      Register ("sort", 2, BI_Sort'Access);
      Register ("sort", 4, BI_Sort_4'Access);
      Register ("keysort", 2, BI_Keysort'Access);

      Register ("write", 1, BI_Write'Access);
      Register ("print", 1, BI_Print'Access);
      Register ("writeq", 1, BI_Writeq'Access);
      Register ("write_canonical", 1, BI_Write_Canonical'Access);
      Register ("write", 2, BI_Write_2'Access);
      Register ("writeq", 2, BI_Writeq_2'Access);
      Register ("write_term", 2, BI_Write_Term'Access);
      Register ("write_term", 3, BI_Write_Term_3'Access);
      Register ("nl", 0, BI_Nl'Access);
      Register ("nl", 1, BI_Nl'Access);
      Register ("tab", 1, BI_Tab'Access);
      Register ("put_char", 1, BI_Put_Char'Access);
      Register ("flush_output", 0, BI_Flush'Access);
      Register ("flush_output", 1, BI_Flush'Access);
      Register ("format", 1, BI_Format_1'Access);
      Register ("format", 2, BI_Format_2'Access);
      Register ("format", 3, BI_Format_3'Access);
      Register ("read", 1, BI_Read'Access);
      Register ("read_term", 2, BI_Read'Access);

      Register ("op", 3, BI_Op'Access);
      Register ("current_op", 3, BI_Current_Op'Access);
      Register ("set_prolog_flag", 2, BI_Set_Flag'Access);
      Register ("current_prolog_flag", 2, BI_Current_Flag'Access);
      Register ("nb_setval", 2, BI_Nb_Setval'Access);
      Register ("nb_getval", 2, BI_Nb_Getval'Access);
   end Install;

end Prolog.Builtins;
