with Ada.Containers.Hashed_Maps;
with Ada.Containers.Vectors;
with Ada.Unchecked_Deallocation;

package body Prolog.Terms is

   procedure Free_Array is new Ada.Unchecked_Deallocation
     (Cell_Array, Cell_Array_Access);

   Heap : Cell_Array_Access := new Cell_Array (1 .. 1_048_576);
   Top  : Index := 0;

   type Trail_Entry is record
      Addr : Index;
      Old  : Cell;
   end record;
   type Trail_Array is array (Positive range <>) of Trail_Entry;
   type Trail_Access is access Trail_Array;
   procedure Free_Trail is new Ada.Unchecked_Deallocation
     (Trail_Array, Trail_Access);

   Trail : Trail_Access := new Trail_Array (1 .. 262_144);
   TTop  : Natural := 0;

   ---------------------------------------------------------------------
   --  Heap
   ---------------------------------------------------------------------

   procedure Reserve (N : Natural) is
   begin
      if Top + N > Heap'Last then
         if Top + N > Max_Heap then
            raise Heap_Overflow;
         end if;
         declare
            Size : Natural := Heap'Last * 2;
         begin
            while Size < Top + N loop
               Size := Size * 2;
            end loop;
            Size := Natural'Min (Size, Max_Heap);
            declare
               Bigger : constant Cell_Array_Access := new Cell_Array (1 .. Size);
            begin
               Bigger (1 .. Top) := Heap (1 .. Top);
               Free_Array (Heap);
               Heap := Bigger;
            end;
         end;
      end if;
   end Reserve;

   function New_Var return Cell is
   begin
      Reserve (1);
      Top := Top + 1;
      Heap (Top) := (T => Ref, Addr => Top);
      return (T => Ref, Addr => Top);
   end New_Var;

   function New_Vars (N : Natural) return Index is
      Base : constant Index := Top;
   begin
      Reserve (N);
      for I in 1 .. N loop
         Heap (Base + I) := (T => Ref, Addr => Base + I);
      end loop;
      Top := Top + N;
      return Base;
   end New_Vars;

   function New_Struct (Name : Atom_Id; Arity : Positive) return Cell is
      F : Index;
   begin
      Reserve (Arity + 1);
      F := Top + 1;
      Heap (F) := (T => Fun, Name => Name, Arity => Arity);
      for I in 1 .. Arity loop
         Heap (F + I) := (T => Ref, Addr => F + I);
      end loop;
      Top := Top + Arity + 1;
      return (T => Str, Fun_At => F);
   end New_Struct;

   procedure Set_Arg (S : Cell; I : Positive; V : Cell) is
   begin
      Heap (S.Fun_At + I) := V;
   end Set_Arg;

   function Mk_Struct (Name : Atom_Id; Args : Cell_Array) return Cell is
   begin
      if Args'Length = 0 then
         return Mk_Atom (Name);
      end if;
      declare
         S : constant Cell := New_Struct (Name, Args'Length);
         K : Positive := 1;
      begin
         for A of Args loop
            Set_Arg (S, K, A);
            K := K + 1;
         end loop;
         return S;
      end;
   end Mk_Struct;

   function Mk_Pair (Name : Atom_Id; A, B : Cell) return Cell is
      S : constant Cell := New_Struct (Name, 2);
   begin
      Set_Arg (S, 1, A);
      Set_Arg (S, 2, B);
      return S;
   end Mk_Pair;

   Dot_Atom : constant Atom_Id := Intern ("[|]");
   Nil_Atom : constant Atom_Id := Intern ("[]");

   function Mk_List (Items : Cell_Array; Tail : Cell) return Cell is
      Result : Cell := Tail;
   begin
      for I in reverse Items'Range loop
         Result := Mk_Pair (Dot_Atom, Items (I), Result);
      end loop;
      return Result;
   end Mk_List;

   ---------------------------------------------------------------------
   --  Inspection
   ---------------------------------------------------------------------

   function Deref (C : Cell) return Cell is
      X : Cell := C;
   begin
      while X.T = Ref loop
         declare
            Y : constant Cell := Heap (X.Addr);
         begin
            exit when Y.T = Ref and then Y.Addr = X.Addr;
            X := Y;
         end;
      end loop;
      return X;
   end Deref;

   function Functor (S : Cell) return Atom_Id is (Heap (S.Fun_At).Name);
   function Arity (S : Cell) return Natural is (Heap (S.Fun_At).Arity);
   function Arg (S : Cell; I : Positive) return Cell is (Heap (S.Fun_At + I));

   function Is_Atom (C : Cell; A : Atom_Id) return Boolean is
     (C.T = Atm and then C.Atom = A);

   function Is_Struct (C : Cell; Name : Atom_Id; N : Natural) return Boolean is
     (C.T = Str and then Heap (C.Fun_At).Name = Name
      and then Heap (C.Fun_At).Arity = N);

   function Name_Of (C : Cell) return Atom_Id is
     (if C.T = Atm then C.Atom else Heap (C.Fun_At).Name);

   function Arity_Of (C : Cell) return Natural is
     (if C.T = Str then Heap (C.Fun_At).Arity else 0);

   function List_Kind (L : Cell) return List_State is
      X : Cell := Deref (L);
   begin
      loop
         if X.T = Ref then
            return Partial;
         elsif Is_Atom (X, Nil_Atom) then
            return Proper;
         elsif Is_Struct (X, Dot_Atom, 2) then
            X := Deref (Arg (X, 2));
         else
            return Not_List;
         end if;
      end loop;
   end List_Kind;

   function List_Length (L : Cell) return Natural is
      X : Cell := Deref (L);
      N : Natural := 0;
   begin
      while Is_Struct (X, Dot_Atom, 2) loop
         N := N + 1;
         X := Deref (Arg (X, 2));
      end loop;
      return N;
   end List_Length;

   function List_Items (L : Cell) return Cell_Array is
      Result : Cell_Array (1 .. List_Length (L));
      X : Cell := Deref (L);
   begin
      for I in Result'Range loop
         Result (I) := Deref (Arg (X, 1));
         X := Deref (Arg (X, 2));
      end loop;
      return Result;
   end List_Items;

   ---------------------------------------------------------------------
   --  Binding
   ---------------------------------------------------------------------

   procedure Push_Trail (Addr : Index) is
   begin
      if TTop = Trail'Last then
         declare
            Bigger : constant Trail_Access :=
              new Trail_Array (1 .. Trail'Last * 2);
         begin
            Bigger (1 .. TTop) := Trail (1 .. TTop);
            Free_Trail (Trail);
            Trail := Bigger;
         end;
      end if;
      TTop := TTop + 1;
      Trail (TTop) := (Addr => Addr, Old => Heap (Addr));
   end Push_Trail;

   procedure Bind (Var : Cell; Value : Cell) is
   begin
      Push_Trail (Var.Addr);
      Heap (Var.Addr) := Value;
   end Bind;

   procedure Set_Cell (Addr : Index; Value : Cell) is
   begin
      Push_Trail (Addr);
      Heap (Addr) := Value;
   end Set_Cell;

   function Get_Cell (Addr : Index) return Cell is (Heap (Addr));

   function Heap_Top return Index is (Top);
   function Trail_Top return Natural is (TTop);

   procedure Undo_To (Mark : Natural) is
   begin
      while TTop > Mark loop
         if Trail (TTop).Addr <= Top then
            Heap (Trail (TTop).Addr) := Trail (TTop).Old;
         end if;
         TTop := TTop - 1;
      end loop;
   end Undo_To;

   procedure Reset_Heap (To : Index) is
   begin
      if To < Top then
         Top := To;
      end if;
   end Reset_Heap;

   ---------------------------------------------------------------------
   --  Unification
   ---------------------------------------------------------------------

   type Pair is record
      A, B : Cell;
   end record;
   package Pair_Stacks is new Ada.Containers.Vectors (Positive, Pair);

   function Unify (A, B : Cell) return Boolean is
      Stack : Pair_Stacks.Vector;
      X, Y  : Cell;
   begin
      Stack.Append (Pair'(A, B));
      while not Stack.Is_Empty loop
         X := Deref (Stack.Last_Element.A);
         Y := Deref (Stack.Last_Element.B);
         Stack.Delete_Last;
         if X.T = Ref then
            if Y.T = Ref then
               if X.Addr /= Y.Addr then
                  --  Bind the newer variable to the older one.
                  if X.Addr < Y.Addr then
                     Bind (Y, X);
                  else
                     Bind (X, Y);
                  end if;
               end if;
            else
               Bind (X, Y);
            end if;
         elsif Y.T = Ref then
            Bind (Y, X);
         else
            case X.T is
               when Atm =>
                  if not (Y.T = Atm and then Y.Atom = X.Atom) then
                     return False;
                  end if;
               when Int =>
                  if not (Y.T = Int and then Y.Ival = X.Ival) then
                     return False;
                  end if;
               when Flt =>
                  if not (Y.T = Flt and then Y.Fval = X.Fval) then
                     return False;
                  end if;
               when Str =>
                  if Y.T /= Str then
                     return False;
                  end if;
                  if X.Fun_At /= Y.Fun_At then
                     declare
                        FX : constant Cell := Heap (X.Fun_At);
                        FY : constant Cell := Heap (Y.Fun_At);
                     begin
                        if FX.Name /= FY.Name or else FX.Arity /= FY.Arity then
                           return False;
                        end if;
                        for I in reverse 1 .. FX.Arity loop
                           Stack.Append
                             (Pair'(Heap (X.Fun_At + I), Heap (Y.Fun_At + I)));
                        end loop;
                     end;
                  end if;
               when others =>
                  return False;
            end case;
         end if;
      end loop;
      return True;
   end Unify;

   ---------------------------------------------------------------------
   --  Standard order
   ---------------------------------------------------------------------

   function Rank (C : Cell) return Natural is
     (case C.T is
         when Ref => 0,
         when Flt | Int => 1,
         when Atm => 3,
         when others => 4);

   function Compare_Numbers (X, Y : Cell) return Integer is
      FX : constant Long_Float :=
        (if X.T = Int then Long_Float (X.Ival) else X.Fval);
      FY : constant Long_Float :=
        (if Y.T = Int then Long_Float (Y.Ival) else Y.Fval);
   begin
      if X.T = Int and then Y.T = Int then
         return (if X.Ival < Y.Ival then -1 elsif X.Ival > Y.Ival then 1
                 else 0);
      end if;
      if FX < FY then
         return -1;
      elsif FX > FY then
         return 1;
      elsif X.T = Y.T then
         return 0;
      elsif X.T = Flt then
         return -1;   --  1.0 @< 1
      else
         return 1;
      end if;
   end Compare_Numbers;

   function Compare_Names (A, B : Atom_Id) return Integer is
   begin
      if A = B then
         return 0;
      end if;
      declare
         SA : constant String := Name (A);
         SB : constant String := Name (B);
      begin
         return (if SA < SB then -1 elsif SA > SB then 1 else 0);
      end;
   end Compare_Names;

   function Compare (A, B : Cell) return Integer is
      X : Cell := Deref (A);
      Y : Cell := Deref (B);
   begin
      loop
         if Rank (X) /= Rank (Y) then
            return (if Rank (X) < Rank (Y) then -1 else 1);
         end if;
         case X.T is
            when Ref =>
               return (if X.Addr < Y.Addr then -1
                       elsif X.Addr > Y.Addr then 1 else 0);
            when Int | Flt =>
               return Compare_Numbers (X, Y);
            when Atm =>
               return Compare_Names (X.Atom, Y.Atom);
            when Str =>
               declare
                  FX : constant Cell := Heap (X.Fun_At);
                  FY : constant Cell := Heap (Y.Fun_At);
                  R  : Integer;
               begin
                  if FX.Arity /= FY.Arity then
                     return (if FX.Arity < FY.Arity then -1 else 1);
                  end if;
                  R := Compare_Names (FX.Name, FY.Name);
                  if R /= 0 then
                     return R;
                  end if;
                  for I in 1 .. FX.Arity - 1 loop
                     R := Compare (Heap (X.Fun_At + I), Heap (Y.Fun_At + I));
                     if R /= 0 then
                        return R;
                     end if;
                  end loop;
                  X := Deref (Heap (X.Fun_At + FX.Arity));
                  Y := Deref (Heap (Y.Fun_At + FY.Arity));
               end;
            when others =>
               return 0;
         end case;
      end loop;
   end Compare;

   function Variant_Equal (A, B : Cell) return Boolean is
     (Compare (A, B) = 0);

   function Is_Ground (C : Cell) return Boolean is
      X : Cell := Deref (C);
   begin
      loop
         case X.T is
            when Ref => return False;
            when Str =>
               declare
                  N : constant Natural := Heap (X.Fun_At).Arity;
               begin
                  for I in 1 .. N - 1 loop
                     if not Is_Ground (Heap (X.Fun_At + I)) then
                        return False;
                     end if;
                  end loop;
                  X := Deref (Heap (X.Fun_At + N));
               end;
            when others => return True;
         end case;
      end loop;
   end Is_Ground;

   ---------------------------------------------------------------------
   --  Stored terms
   ---------------------------------------------------------------------

   function Hash_Index (I : Index) return Ada.Containers.Hash_Type is
     (Ada.Containers.Hash_Type'Mod (I));
   package Var_Maps is new Ada.Containers.Hashed_Maps
     (Index, Positive, Hash_Index, "=");
   package Cell_Vectors is new Ada.Containers.Vectors (Positive, Cell);

   function Store (T : Cell) return Stored is
      subtype Count_Type is Ada.Containers.Count_Type;
      Code  : Cell_Vectors.Vector;
      Vars  : Var_Maps.Map;

      function Leaf (C : Cell) return Cell is
      begin
         if C.T = Ref then
            declare
               Pos : constant Var_Maps.Cursor := Vars.Find (C.Addr);
            begin
               if Var_Maps.Has_Element (Pos) then
                  return (T => Slot, Slot_No => Var_Maps.Element (Pos));
               end if;
               Vars.Insert (C.Addr, Natural (Vars.Length) + 1);
               return (T => Slot, Slot_No => Natural (Vars.Length));
            end;
         end if;
         return C;
      end Leaf;

      --  Copy the compound X into Code; return the Str cell for it.
      --  Recurse on all arguments but the last, and loop on the last, so
      --  long lists do not deepen the stack.
      function Put (C : Cell) return Cell is
         X      : Cell := C;
         Result : Cell;
         Dest   : Natural := 0;   --  Code slot waiting for a value
      begin
         loop
            declare
               F : constant Cell := Heap (X.Fun_At);
               P : constant Positive := Natural (Code.Length) + 1;
               Here : constant Cell := (T => Str, Fun_At => P);
            begin
               if Dest = 0 then
                  Result := Here;
               else
                  Code.Replace_Element (Dest, Here);
               end if;
               Code.Append (F);
               Code.Append ((T => Atm, Atom => 0), Count_Type (F.Arity));
               for I in 1 .. F.Arity - 1 loop
                  declare
                     A : constant Cell := Deref (Heap (X.Fun_At + I));
                  begin
                     if A.T = Str then
                        Code.Replace_Element (P + I, Put (A));
                     else
                        Code.Replace_Element (P + I, Leaf (A));
                     end if;
                  end;
               end loop;
               declare
                  A : constant Cell := Deref (Heap (X.Fun_At + F.Arity));
               begin
                  if A.T = Str then
                     Dest := P + F.Arity;
                     X := A;
                  else
                     Code.Replace_Element (P + F.Arity, Leaf (A));
                     return Result;
                  end if;
               end;
            end;
         end loop;
      end Put;

      X : constant Cell := Deref (T);
      S : Stored;
   begin
      if X.T = Str then
         S.Root := Put (X);
      else
         S.Root := Leaf (X);
      end if;
      S.Vars := Natural (Vars.Length);
      if not Code.Is_Empty then
         S.Code := new Cell_Array (1 .. Natural (Code.Length));
         for I in S.Code'Range loop
            S.Code (I) := Code.Element (I);
         end loop;
      end if;
      return S;
   end Store;

   function Load_With (S : Stored; Base : Index) return Cell is
      Offset : Index;

      function Relocate (C : Cell) return Cell is
        (case C.T is
            when Str  => (T => Str, Fun_At => C.Fun_At + Offset),
            when Slot => (T => Ref, Addr => Base + C.Slot_No),
            when others => C);
   begin
      if S.Code /= null then
         Reserve (S.Code'Length);
         Offset := Top;
         for I in S.Code'Range loop
            Heap (Offset + I) := Relocate (S.Code (I));
         end loop;
         Top := Top + S.Code'Length;
      else
         Offset := Top;
      end if;
      return Relocate (S.Root);
   end Load_With;

   function Load (S : Stored) return Cell is
      Base : constant Index := New_Vars (S.Vars);
   begin
      return Load_With (S, Base);
   end Load;

   function Copy (T : Cell) return Cell is
      S : Stored := Store (T);
      R : constant Cell := Load (S);
   begin
      Free (S);
      return R;
   end Copy;

   procedure Free (S : in out Stored) is
   begin
      if S.Code /= null then
         Free_Array (S.Code);
      end if;
   end Free;

end Prolog.Terms;
