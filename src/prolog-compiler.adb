with Ada.Containers.Generic_Array_Sort;
with Ada.Containers.Hashed_Maps;
with Ada.Containers.Ordered_Maps;
with Ada.Containers.Vectors;
with Ada.Directories;       use Ada.Directories;
with Ada.Exceptions;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;
with GNAT.OS_Lib;
with Prolog.Atoms;          use Prolog.Atoms;
with Prolog.Database;       use Prolog.Database;
with Prolog.Engine;
with Prolog.Known;
with Prolog.Op_Tables;
with Prolog.Ops;
with Prolog.Reader;
with Prolog.Terms;          use Prolog.Terms;

package body Prolog.Compiler is

   LF : constant Character := ASCII.LF;

   Max_Depth : constant := 24;
   --  Head arguments nested deeper than this (long lists) are matched by
   --  building the term and unifying, to keep the generated code flat.

   --  State captured by Start --------------------------------------------

   type Op_List_Access is access Prolog.Ops.Op_List;
   Start_Ops : Op_List_Access;

   package Stored_Vectors is new Ada.Containers.Vectors (Positive, Stored);
   Init_Goals : Stored_Vectors.Vector;

   procedure Record_Init (Goal : Cell) is
   begin
      Init_Goals.Append (Store (Goal));
   end Record_Init;

   procedure Start is
   begin
      Start_Ops := new Prolog.Ops.Op_List'(Prolog.Ops.All_Ops);
      Init_Goals.Clear;
      Prolog.Engine.Initialization_Hook := Record_Init'Access;
   end Start;

   --  Text helpers ---------------------------------------------------------

   function Img (N : Long_Long_Integer) return String is
     (Ada.Strings.Fixed.Trim (Long_Long_Integer'Image (N), Ada.Strings.Both));
   function Img (N : Integer) return String is
     (Img (Long_Long_Integer (N)));

   function Ada_String (S : String) return String is
      R        : Unbounded_String := To_Unbounded_String ("""");
      In_Quote : Boolean := True;
   begin
      for Ch of S loop
         if Ch in ' ' .. '~' then
            if not In_Quote then
               Append (R, " & """);
               In_Quote := True;
            end if;
            Append (R, (if Ch = '"' then """""" else (1 => Ch)));
         else
            if In_Quote then
               Append (R, """");
               In_Quote := False;
            end if;
            Append (R, " & Character'Val ("
                    & Img (Integer (Character'Pos (Ch))) & ")");
         end if;
      end loop;
      if In_Quote then
         Append (R, """");
      end if;
      return To_String (R);
   end Ada_String;

   function Float_Lit (F : Long_Float) return String is
   begin
      if F = 0.0 then
         return (if Long_Float'Copy_Sign (1.0, F) < 0.0
                 then "Long_Float'Copy_Sign (0.0, -1.0)" else "0.0");
      end if;
      declare
         E : constant Integer := Long_Float'Exponent (F);
         M : constant Long_Long_Integer :=
           Long_Long_Integer (Long_Float'Scaling (F, 53 - E));
      begin
         --  Exact: M has at most 53 bits and the scaling is by a power of 2.
         return "Long_Float'Scaling (" & Img (M) & ".0, "
           & Img (E - 53) & ")";
      end;
   end Float_Lit;

   --  Output buffers ---------------------------------------------------------

   Code_Buf  : aliased Unbounded_String;   --  tables and clause wrappers
   Spark_Buf : aliased Unbounded_String;   --  clause code (Compiled_Clauses body)
   Spec_Buf  : aliased Unbounded_String;   --  its spec
   Clause_Buf : aliased Unbounded_String;  --  one clause's statements
   Reg_Buf   : aliased Unbounded_String;   --  Register, after the atoms
   Atom_Buf  : aliased Unbounded_String;   --  Set_Atom calls
   Buf       : access Unbounded_String := Code_Buf'Access;
   Ind       : Natural := 0;

   procedure PL (S : String) is
   begin
      Append (Buf.all, (1 .. Ind => ' '));
      Append (Buf.all, S);
      Append (Buf.all, LF);
   end PL;

   procedure Write_File (Path : String; Text : Unbounded_String) is
      use Ada.Text_IO;
      F     : File_Type;
      Chunk : constant := 65_536;
      I     : Positive := 1;
   begin
      Create (F, Out_File, Path);
      while I <= Length (Text) loop
         Put (F, Slice (Text, I, Natural'Min (I + Chunk - 1, Length (Text))));
         I := I + Chunk;
      end loop;
      Close (F);
   end Write_File;

   --  Atom numbering ---------------------------------------------------------

   function Hash (A : Atom_Id) return Ada.Containers.Hash_Type is
     (Ada.Containers.Hash_Type (A));
   package Atom_Maps is new Ada.Containers.Hashed_Maps
     (Atom_Id, Positive, Hash, "=");
   package Atom_Vectors is new Ada.Containers.Vectors (Positive, Atom_Id);
   Atom_Num  : Atom_Maps.Map;
   Atom_List : Atom_Vectors.Vector;

   function AN (A : Atom_Id) return String is
      C : constant Atom_Maps.Cursor := Atom_Num.Find (A);
   begin
      if Atom_Maps.Has_Element (C) then
         return Img (Atom_Maps.Element (C));
      end if;
      Atom_List.Append (A);
      Atom_Num.Insert (A, Atom_List.Last_Index);
      return Img (Atom_List.Last_Index);
   end AN;

   --  Variables of the clause being compiled ---------------------------------

   package Var_Maps is new Ada.Containers.Ordered_Maps (Prolog.Terms.Index, Positive);
   package Nat_Vectors is new Ada.Containers.Vectors (Positive, Natural);
   package Bool_Vectors is new Ada.Containers.Vectors (Positive, Boolean);
   use type Bool_Vectors.Vector;

   Var_Num  : Var_Maps.Map;
   Var_Uses : Nat_Vectors.Vector;
   Seen     : Bool_Vectors.Vector;   --  has a value in V (K)

   type Var_Mode is (Clause_Vars, All_Vars);
   Mode : Var_Mode := Clause_Vars;
   --  Clause_Vars: a variable used once is built as New_Var on the spot
   --  and skipped in heads. All_Vars: every variable is in V.

   procedure Scan (T : Cell) is
      D : constant Cell := Deref (T);
   begin
      case D.T is
         when Ref =>
            declare
               C : constant Var_Maps.Cursor := Var_Num.Find (D.Addr);
            begin
               if Var_Maps.Has_Element (C) then
                  declare
                     K : constant Positive := Var_Maps.Element (C);
                  begin
                     Var_Uses (K) := Var_Uses (K) + 1;
                  end;
               else
                  Var_Uses.Append (1);
                  Seen.Append (False);
                  Var_Num.Insert (D.Addr, Var_Uses.Last_Index);
               end if;
            end;
         when Str =>
            for I in 1 .. Arity (D) loop
               Scan (Arg (D, I));
            end loop;
         when others =>
            null;
      end case;
   end Scan;

   procedure Reset_Vars is
   begin
      Var_Num.Clear;
      Var_Uses.Clear;
      Seen.Clear;
   end Reset_Vars;

   function Var_K (D : Cell) return Positive is (Var_Num.Element (D.Addr));

   function Single (K : Positive) return Boolean is
     (Mode = Clause_Vars and then Var_Uses (K) = 1);

   function Is_List_Cell (D : Cell) return Boolean is
     (D.T = Str and then Functor (D) = Known.Dot and then Arity (D) = 2);

   --  Building terms ---------------------------------------------------------

   function Build (T : Cell) return Unbounded_String;
   --  An Ada expression that builds T; every variable used more than once
   --  must already be in V.

   function Build (T : Cell) return Unbounded_String is
      D : constant Cell := Deref (T);
      R : Unbounded_String;
   begin
      case D.T is
         when Ref =>
            declare
               K : constant Positive := Var_K (D);
            begin
               return To_Unbounded_String
                 (if Single (K) then "New_Var" else "V (" & Img (K) & ")");
            end;
         when Atm =>
            return To_Unbounded_String ("C (" & AN (D.Atom) & ")");
         when Int =>
            return To_Unbounded_String ("Mk_Int (" & Img (D.Ival) & ")");
         when Flt =>
            return To_Unbounded_String ("Mk_Float (" & Float_Lit (D.Fval) & ")");
         when Str =>
            if Is_List_Cell (D) then
               declare
                  L : Cell := D;
                  N : Natural := 0;
               begin
                  R := To_Unbounded_String ("Mk_List ((");
                  while Is_List_Cell (L) loop
                     N := N + 1;
                     if N > 1 then
                        Append (R, "," & LF & "  ");
                     end if;
                     Append (R, Img (N) & " => ");
                     Append (R, Build (Arg (L, 1)));
                     L := Deref (Arg (L, 2));
                  end loop;
                  Append (R, ")," & LF & "  ");
                  Append (R, Build (L));
                  Append (R, ")");
               end;
            else
               R := To_Unbounded_String
                 ("Mk_Struct (A (" & AN (Functor (D)) & "), (");
               for I in 1 .. Arity (D) loop
                  if I > 1 then
                     Append (R, "," & LF & "  ");
                  end if;
                  Append (R, Img (I) & " => ");
                  Append (R, Build (Arg (D, I)));
               end loop;
               Append (R, "))");
            end if;
            return R;
         when others =>
            raise Program_Error with "unexpected cell in clause";
      end case;
   end Build;

   --  Clause code is SPARK (Prolog.Clause_API): no function has a side
   --  effect, so a term is built bottom-up into temporaries T (N), and a
   --  head test is a procedure with an OK result.

   Temps   : Natural := 0;       --  temporaries of the clause being compiled
   Uses_OK : Boolean := False;   --  it tests a head argument

   function Operand (T : Cell) return String;
   --  Emit statements that build T; the result names it. Every variable used
   --  more than once must already be in V.

   function New_Temp return String is
   begin
      Temps := Temps + 1;
      return "T" & Img (Temps);
   end New_Temp;

   function Operand (T : Cell) return String is
      D : constant Cell := Deref (T);
   begin
      case D.T is
         when Ref =>
            declare
               K : constant Positive := Var_K (D);
            begin
               if Single (K) then
                  declare
                     R : constant String := New_Temp;
                  begin
                     PL ("New_Var (" & R & ");");
                     return R;
                  end;
               end if;
               return "V" & Img (K);
            end;
         when Atm =>
            return "Atom (" & AN (D.Atom) & ")";
         when Int =>
            return "Int (" & Img (D.Ival) & ")";
         when Flt =>
            return "Flt (" & Float_Lit (D.Fval) & ")";
         when Str =>
            declare
               Items : Unbounded_String;
               N     : Natural := 0;
               L     : Cell := D;
            begin
               if Is_List_Cell (D) then
                  while Is_List_Cell (L) loop
                     N := N + 1;
                     Append (Items, (if N > 1 then ", " else "")
                             & Img (N) & " => " & Operand (Arg (L, 1)));
                     L := Deref (Arg (L, 2));
                  end loop;
                  declare
                     Tail : constant String := Operand (L);
                     R    : constant String := New_Temp;
                  begin
                     PL ("Mk_List ((" & To_String (Items) & "), " & Tail
                         & ", " & R & ");");
                     return R;
                  end;
               end if;
               for I in 1 .. Arity (D) loop
                  Append (Items, (if I > 1 then ", " else "")
                          & Img (I) & " => " & Operand (Arg (D, I)));
               end loop;
               declare
                  R : constant String := New_Temp;
               begin
                  PL ("Mk_Struct (" & AN (Functor (D)) & ", ("
                      & To_String (Items) & "), " & R & ");");
                  return R;
               end;
            end;
         when others =>
            raise Program_Error with "unexpected cell in clause";
      end case;
   end Operand;

   procedure Declare_Vars (T : Cell) is
      --  Give each variable of T that is used again a fresh value.
      D : constant Cell := Deref (T);
   begin
      case D.T is
         when Ref =>
            declare
               K : constant Positive := Var_K (D);
            begin
               if not Single (K) and then not Seen (K) then
                  PL ("New_Var (V" & Img (K) & ");");
                  Seen (K) := True;
               end if;
            end;
         when Str =>
            for I in 1 .. Arity (D) loop
               Declare_Vars (Arg (D, I));
            end loop;
         when others =>
            null;
      end case;
   end Declare_Vars;

   --  Matching heads ---------------------------------------------------------

   Struct_No : Natural := 0;

   procedure Fail_Unless (Call : String) is
      --  Call is a procedure call missing its final OK argument.
   begin
      Uses_OK := True;
      PL (Call & ", OK);");
      PL ("if not OK then");
      PL ("   return;");
      PL ("end if;");
   end Fail_Unless;

   function Deeper_Than (T : Cell; Limit : Natural) return Boolean is
      D : constant Cell := Deref (T);
   begin
      if D.T /= Str then
         return False;
      elsif Limit = 0 then
         return True;
      end if;
      for I in 1 .. Arity (D) loop
         if Deeper_Than (Arg (D, I), Limit - 1) then
            return True;
         end if;
      end loop;
      return False;
   end Deeper_Than;

   procedure Match (T : Cell; E : String);
   --  Code that unifies the term at expression E with T.

   procedure Write_Arg (T : Cell; S : String; I : Positive) is
      --  Write mode: argument I of the new structure S is a fresh
      --  variable; make it T.
      D : constant Cell := Deref (T);
      Place : constant String := S & ", " & Img (I);
   begin
      if D.T = Ref then
         declare
            K : constant Positive := Var_K (D);
         begin
            if Single (K) then
               null;
            elsif not Seen (K) then
               PL ("V" & Img (K) & " := Arg (" & Place & ");");
               Seen (K) := True;
            else
               PL ("Set_Arg (" & Place & ", V" & Img (K) & ");");
            end if;
         end;
      else
         Declare_Vars (D);
         declare
            R : constant String := Operand (D);
         begin
            PL ("Set_Arg (" & Place & ", " & R & ");");
         end;
      end if;
   end Write_Arg;

   procedure Match (T : Cell; E : String) is
      D : constant Cell := Deref (T);
   begin
      case D.T is
         when Ref =>
            declare
               K : constant Positive := Var_K (D);
            begin
               if Single (K) then
                  null;
               elsif not Seen (K) then
                  PL ("V" & Img (K) & " := " & E & ";");
                  Seen (K) := True;
               else
                  Fail_Unless ("Unify (V" & Img (K) & ", " & E);
               end if;
            end;
         when Atm =>
            Fail_Unless ("Get_Atom (" & E & ", " & AN (D.Atom));
         when Int =>
            Fail_Unless ("Get_Int (" & E & ", " & Img (D.Ival));
         when Flt =>
            Fail_Unless ("Get_Float (" & E & ", " & Float_Lit (D.Fval));
         when Str =>
            if Deeper_Than (D, Max_Depth) then
               Declare_Vars (D);
               declare
                  R : constant String := Operand (D);
               begin
                  Fail_Unless ("Unify (" & E & ", " & R);
               end;
               return;
            end if;
            Struct_No := Struct_No + 1;
            declare
               N     : constant String := Img (Struct_No);
               S     : constant String := "S" & N;
               M     : constant String := "M" & N;
               Saved : constant Bool_Vectors.Vector := Seen;
            begin
               PL ("declare");
               PL ("   " & S & " : Cell;");
               PL ("   " & M & " : Match_Mode;");
               PL ("begin");
               Ind := Ind + 3;
               PL ("Get_Struct (" & E & ", " & AN (Functor (D)) & ", "
                   & Img (Arity (D)) & ", " & S & ", " & M & ");");
               PL ("case " & M & " is");
               PL ("   when No_Match =>");
               PL ("      return;");
               PL ("   when Write =>");
               Ind := Ind + 6;
               PL ("null;");
               for I in 1 .. Arity (D) loop
                  Write_Arg (Arg (D, I), S, I);
               end loop;
               Ind := Ind - 6;
               PL ("   when Read =>");
               Ind := Ind + 6;
               declare
                  After_Write : constant Bool_Vectors.Vector := Seen;
               begin
                  Seen := Saved;
                  PL ("null;");
                  for I in 1 .. Arity (D) loop
                     Match (Arg (D, I), "Arg (" & S & ", " & Img (I) & ")");
                  end loop;
                  pragma Assert (Seen = After_Write);
               end;
               Ind := Ind - 6;
               PL ("end case;");
               Ind := Ind - 3;
               PL ("end;");
            end;
         when others =>
            raise Program_Error with "unexpected cell in clause";
      end case;
   end Match;

   --  Predicates ---------------------------------------------------------------

   function Before (L, R : Pred_Access) return Boolean is
     (Name (L.Name) < Name (R.Name)
      or else (Name (L.Name) = Name (R.Name) and then L.Arity < R.Arity));

   procedure Sort is new Ada.Containers.Generic_Array_Sort
     (Positive, Pred_Access, Pred_Array, Before);

   function Wanted (P : Pred_Access) return Boolean is
     (not P.Library
      and then (P.Dynamic or else P.Multifile or else Has_Clauses (P)));
   --  The program's predicates that exist: as in the engine, a dynamic or
   --  multifile declaration makes a predicate known without clauses.

   type Clause_Terms is array (Positive range <>) of Cell;

   function Alive (P : Pred_Access) return Clause_Terms is
      --  The clauses alive now, in order, loaded onto the heap.
      N   : Natural := 0;
      Pos : Clause_Pos := First (P);
   begin
      while Pos /= 0 loop
         if Clause_At (P, Pos).Died = Natural'Last then
            N := N + 1;
         end if;
         Pos := Next (P, Pos);
      end loop;
      declare
         R : Clause_Terms (1 .. N);
         J : Natural := 0;
      begin
         Pos := First (P);
         while Pos /= 0 loop
            if Clause_At (P, Pos).Died = Natural'Last then
               J := J + 1;
               R (J) := Load (Clause_At (P, Pos).Term);
            end if;
            Pos := Next (P, Pos);
         end loop;
         return R;
      end;
   end Alive;

   function Is_Table (P : Pred_Access; Cs : Clause_Terms) return Boolean is
   begin
      if P.Arity = 0 or else Cs'Length = 0 then
         return False;
      end if;
      for T of Cs loop
         if not Is_Atom (Deref (Arg (T, 2)), Known.True_A) then
            return False;
         end if;
         for I in 1 .. P.Arity loop
            if not Is_Atomic (Deref (Arg (Deref (Arg (T, 1)), I))) then
               return False;
            end if;
         end loop;
      end loop;
      return True;
   end Is_Table;

   function Value_Lit (D : Cell) return String is
     (case D.T is
         when Atm => "(V_Atom, " & AN (D.Atom) & ", 0, 0.0)",
         when Int => "(V_Int, 0, " & Img (D.Ival) & ", 0.0)",
         when Flt => "(V_Float, 0, 0, " & Float_Lit (D.Fval) & ")",
         when others => raise Program_Error);

   procedure Emit_Table (Id : String; P : Pred_Access; Cs : Clause_Terms) is
   begin
      PL ("Table_" & Id & " : constant Fact_Table :=");
      for R in Cs'Range loop
         declare
            H    : constant Cell := Deref (Arg (Cs (R), 1));
            Line : Unbounded_String := To_Unbounded_String
              ((if R = Cs'First then "  (" else "   ") & Img (R) & " => (");
         begin
            for I in 1 .. P.Arity loop
               if I > 1 then
                  Append (Line, ", ");
               end if;
               Append (Line, Img (I) & " => " & Value_Lit (Deref (Arg (H, I))));
            end loop;
            Append (Line, (if R = Cs'Last then "));" else "),"));
            PL (To_String (Line));
         end;
      end loop;
      PL ("");
      PL ("function Code_" & Id
          & " (G : Cell; I : Positive; B : out Cell) return Boolean is");
      PL ("  (Match_Fact (G, Table_" & Id & ", I, B));");
      PL ("");
   end Emit_Table;

   procedure Emit_Code (Id : String; P : Pred_Access; Cs : Clause_Terms) is
      Proc : constant String :=
        "procedure Code_" & Id
        & " (G : Cell; I : Positive; B : out Cell; Found : out Boolean)";
   begin
      --  The SPARK clause code.
      Buf := Spec_Buf'Access;
      Ind := 3;
      PL (Proc);
      PL ("  with Pre => Arity_Of (G) = " & Img (P.Arity) & ";");
      PL ("--  " & Name (P.Name) & "/" & Img (P.Arity));
      PL ("");
      Buf := Spark_Buf'Access;
      PL ("--  " & Name (P.Name) & "/" & Img (P.Arity));
      PL (Proc & " is");
      PL ("begin");
      PL ("   B := Null_Cell;");
      PL ("   Found := False;");
      PL ("   case I is");
      for J in Cs'Range loop
         declare
            H      : constant Cell := Deref (Arg (Cs (J), 1));
            Body_T : constant Cell := Deref (Arg (Cs (J), 2));
            Outer  : constant Natural := Ind;
         begin
            Reset_Vars;
            Struct_No := 0;
            Temps := 0;
            Uses_OK := False;
            Scan (H);
            Scan (Body_T);
            --  Statements first, into Clause_Buf: the declarations need
            --  the count of temporaries.
            Clause_Buf := Null_Unbounded_String;
            Buf := Clause_Buf'Access;
            Ind := Outer + 12;
            for I in 1 .. P.Arity loop
               Match (Arg (H, I), "Arg (G, " & Img (I) & ")");
            end loop;
            Declare_Vars (Body_T);
            declare
               R : constant String := Operand (Body_T);
            begin
               PL ("B := " & R & ";");
            end;
            PL ("Found := True;");
            Buf := Spark_Buf'Access;
            Ind := Outer;
            PL ("      when " & Img (J) & " =>");
            PL ("         declare");
            --  Separate variables, not arrays: flow analysis follows each
            --  one, so none needs a default value.
            for K in 1 .. Natural (Var_Uses.Length) loop
               if not Single (K) then
                  PL ("            V" & Img (K) & " : Cell;");
               end if;
            end loop;
            for K in 1 .. Temps loop
               PL ("            T" & Img (K) & " : Cell;");
            end loop;
            if Uses_OK then
               PL ("            OK : Boolean;");
            end if;
            PL ("         begin");
            Append (Spark_Buf, Clause_Buf);
            PL ("         end;");
         end;
      end loop;
      PL ("      when others =>");
      PL ("         B := Atom (" & AN (Known.True_A) & ");");
      PL ("   end case;");
      PL ("end Code_" & Id & ";");
      PL ("");

      --  The wrapper the database calls.
      Buf := Code_Buf'Access;
      PL ("function Code_" & Id
          & " (G : Cell; I : Positive; B : out Cell) return Boolean is");
      PL ("   R : Prolog.Clause_API.Cell;");
      PL ("   F : Boolean;");
      PL ("begin");
      PL ("   Compiled_Clauses.Code_" & Id & " (To_API (G), I, R, F);");
      PL ("   B := From_API (R);");
      PL ("   return F;");
      PL ("end Code_" & Id & ";");
      PL ("");
   end Emit_Code;

   function Bool (B : Boolean) return String is
     (if B then "True" else "False");

   procedure Emit_Ops is
      use Prolog.Ops;
      use type Prolog.Op_Tables.Op_Class;
      use type Prolog.Op_Tables.Op_Def;
      Now : constant Op_List := All_Ops;
   begin
      --  Operators the program removed, then those it added or changed.
      for E of Start_Ops.all loop
         if Lookup (E.Name, Class_Of (E.Kind)).Priority = 0 then
            PL ("Prolog.Ops.Define (A (" & AN (E.Name) & "), 0, "
                & "Prolog.Op_Tables." & Prolog.Op_Tables.Op_Type'Image (E.Kind)
                & ");");
         end if;
      end loop;
      for E of Now loop
         declare
            Was : Op_Def := Prolog.Op_Tables.No_Op;
         begin
            for S of Start_Ops.all loop
               if S.Name = E.Name and then Class_Of (S.Kind) = Class_Of (E.Kind)
               then
                  Was := (Priority => S.Priority, Kind => S.Kind);
               end if;
            end loop;
            if Was /= (Priority => E.Priority, Kind => E.Kind) then
               PL ("Prolog.Ops.Define (A (" & AN (E.Name) & "), "
                   & Img (Integer (E.Priority)) & ", Prolog.Op_Tables."
                   & Prolog.Op_Tables.Op_Type'Image (E.Kind) & ");");
            end if;
         end;
      end loop;
   end Emit_Ops;

   --  Building -----------------------------------------------------------------

   function Run_Gprbuild (Project : String) return Boolean is
      use GNAT.OS_Lib;
      Gpr : GNAT.OS_Lib.String_Access := Locate_Exec_On_Path ("gprbuild");
   begin
      if Gpr = null then
         Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error,
                               "gprbuild not found on PATH");
         return False;
      end if;
      declare
         Args : Argument_List :=
           [new String'("-q"), new String'("-j0"), new String'("-p"),
            new String'("-P"), new String'(Project)];
         Code : constant Integer := Spawn (Gpr.all, Args);
      begin
         for A of Args loop
            Free (A);
         end loop;
         Free (Gpr);
         return Code = 0;
      end;
   end Run_Gprbuild;

   function Finish
     (Out_Dir     : String;
      Exe_Name    : String;
      Runtime_Dir : String;
      Build       : Boolean) return Boolean
   is
      use Ada.Text_IO;
      Mark       : constant Prolog.Terms.Index := Heap_Top;
      Trail      : constant Natural := Trail_Top;
      Count      : Natural := 0;
      Pred_Count : Natural := 0;
      Clauses    : Natural := 0;
      Tables     : Natural := 0;
      Spark_Count : Natural := 0;
   begin
      if not Exists (Compose (Runtime_Dir, "prolog-runtime.ads")) then
         Put_Line (Standard_Error, "ada-prolog sources not found in "
                   & Runtime_Dir & " (use --runtime DIR)");
         return False;
      end if;
      Prolog.Engine.Initialization_Hook := null;
      Code_Buf := Null_Unbounded_String;
      Spark_Buf := Null_Unbounded_String;
      Spec_Buf := Null_Unbounded_String;
      Reg_Buf := Null_Unbounded_String;
      Atom_Buf := Null_Unbounded_String;
      Atom_Num.Clear;
      Atom_List.Clear;

      declare
         All_P : constant Pred_Array := All_Preds;
      begin
         for P of All_P loop
            if Wanted (P) then
               Count := Count + 1;
            end if;
         end loop;
         declare
            Ps : Pred_Array (1 .. Count);
         begin
            Count := 0;
            for P of All_P loop
               if Wanted (P) then
                  Count := Count + 1;
                  Ps (Count) := P;
               end if;
            end loop;
            Sort (Ps);

            for K in Ps'Range loop
               declare
                  P  : constant Pred_Access := Ps (K);
                  Id : constant String := Img (K);
                  Cs : constant Clause_Terms := Alive (P);
               begin
                  Buf := Code_Buf'Access;
                  Ind := 3;
                  PL ("--  " & Name (P.Name) & "/" & Img (P.Arity));
                  if Is_Table (P, Cs) then
                     Emit_Table (Id, P, Cs);
                     Tables := Tables + 1;
                  else
                     Emit_Code (Id, P, Cs);
                     Spark_Count := Spark_Count + 1;
                  end if;
                  Buf := Reg_Buf'Access;
                  Ind := 3;
                  PL ("Define (A (" & AN (P.Name) & "), " & Img (P.Arity)
                      & ", " & Img (Integer (Cs'Length)) & ", Code_" & Id & "'Access,");
                  PL ("        Dynamic => " & Bool (P.Dynamic)
                      & ", Multifile => " & Bool (P.Multifile)
                      & ", Discontiguous => " & Bool (P.Discontiguous) & ",");
                  PL ("        File => " & Ada_String (Name (P.File)) & ");");
                  Pred_Count := Pred_Count + 1;
                  Clauses := Clauses + Cs'Length;
               end;
               Undo_To (Trail);
               Reset_Heap (Mark);
            end loop;
         end;
      end;

      --  Flags, operators and initialization goals.
      Buf := Reg_Buf'Access;
      Ind := 3;
      PL ("Prolog.Reader.Double_Quotes := Prolog.Reader."
          & Prolog.Reader.Quote_Mode'Image (Prolog.Reader.Double_Quotes) & ";");
      PL ("Prolog.Reader.Back_Quotes := Prolog.Reader."
          & Prolog.Reader.Quote_Mode'Image (Prolog.Reader.Back_Quotes) & ";");
      PL ("Prolog.Engine.Unknown_Error := "
          & Bool (Prolog.Engine.Unknown_Error) & ";");
      Emit_Ops;
      Mode := All_Vars;
      for S of Init_Goals loop
         declare
            G : constant Cell := Load (S);
         begin
            Reset_Vars;
            Scan (G);
            PL ("declare");
            PL ("   V : Cell_Array (1 .. "
                & Img (Natural (Var_Uses.Length)) & ");");
            PL ("begin");
            PL ("   for X of V loop");
            PL ("      X := New_Var;");
            PL ("   end loop;");
            PL ("   Add_Initialization (" & To_String (Prolog.Compiler.Build (G)) & ");");
            PL ("end;");
         end;
         Undo_To (Trail);
         Reset_Heap (Mark);
      end loop;
      Mode := Clause_Vars;
      Init_Goals.Clear;

      --  Atoms last, once every one has been numbered.
      if AN (Known.True_A) = "" then   --  always numbered
         raise Program_Error;
      end if;
      Buf := Atom_Buf'Access;
      Ind := 3;
      PL ("Set_Atom_Count (" & Img (Natural (Atom_List.Length)) & ");");
      for K in 1 .. Atom_List.Last_Index loop
         PL ("Set_Atom (" & Img (K) & ", " & Ada_String (Name (Atom_List.Element (K)))
             & ");");
      end loop;

      Create_Path (Out_Dir);
      Write_File (Compose (Out_Dir, "compiled_program.ads"),
                  To_Unbounded_String
                    ("--  Generated by adaprolog --compile. Do not edit." & LF
                     & "package Compiled_Program is" & LF
                     & "   procedure Register;" & LF
                     & "end Compiled_Program;" & LF));
      --  The clause code, in SPARK: tools/prove-compiled.sh proves it.
      Write_File
        (Compose (Out_Dir, "compiled_clauses.ads"),
         "--  Generated by adaprolog --compile. Do not edit." & LF
         & "with Prolog.Clause_API; use Prolog.Clause_API;" & LF & LF
         & "package Compiled_Clauses with SPARK_Mode is" & LF & LF
         & Spec_Buf
         & (if Spark_Count = 0 then "   pragma Elaborate_Body;" & LF else "")
         & "end Compiled_Clauses;" & LF);
      Write_File
        (Compose (Out_Dir, "compiled_clauses.adb"),
         "--  Generated by adaprolog --compile. Do not edit." & LF
         & "package body Compiled_Clauses with SPARK_Mode is" & LF & LF
         & "   --  Each clause first sets B and Found for the paths that fail." & LF
         & "   pragma Warnings (GNATprove, Off, ""unused assignment""," & LF
         & "                    Reason => ""B is a default for failing paths"");" & LF
         & LF
         & Spark_Buf
         & "end Compiled_Clauses;" & LF);
      Write_File
        (Compose (Out_Dir, "compiled_program.adb"),
         "--  Generated by adaprolog --compile. Do not edit." & LF
         & "with Compiled_Clauses;" & LF
         & "with Prolog.Clause_API;" & LF
         & "with Prolog.Clause_API.Conversions;" & LF
         & "use Prolog.Clause_API.Conversions;" & LF
         & "with Prolog.Engine;" & LF
         & "with Prolog.Op_Tables;" & LF
         & "with Prolog.Ops;" & LF
         & "with Prolog.Reader;" & LF
         & "with Prolog.Runtime; use Prolog.Runtime;" & LF
         & "with Prolog.Terms;   use Prolog.Terms;" & LF & LF
         & "package body Compiled_Program is" & LF & LF
         & Code_Buf
         & "   procedure Register is" & LF
         & "   begin" & LF
         & Atom_Buf & Reg_Buf
         & "   end Register;" & LF & LF
         & "end Compiled_Program;" & LF);
      Write_File (Compose (Out_Dir, "main.adb"), To_Unbounded_String
        ("--  Generated by adaprolog --compile. Do not edit." & LF
         & "with Compiled_Program;" & LF
         & "with Prolog.Main;" & LF & LF
         & "procedure Main is" & LF
         & "begin" & LF
         & "   Prolog.Main.Run (Compiled_Program.Register'Access, "
         & Ada_String (Exe_Name) & ");" & LF
         & "end Main;" & LF));
      Write_File (Compose (Out_Dir, "program.gpr"), To_Unbounded_String
        ("--  Generated by adaprolog --compile." & LF
         & "project Program is" & LF
         & "   for Source_Dirs use ("".""," & LF
         & "                        " & Ada_String (Full_Name (Runtime_Dir))
         & ");" & LF
         & "   for Object_Dir use ""obj"";" & LF
         & "   for Exec_Dir use ""."";" & LF
         & "   for Main use (""main.adb"");" & LF & LF
         & "   package Builder is" & LF
         & "      for Executable (""main.adb"") use "
         & Ada_String (Exe_Name) & ";" & LF
         & "   end Builder;" & LF & LF
         & "   package Compiler is" & LF
         & "      for Default_Switches (""Ada"") use" & LF
         & "        (""-gnat2022"", ""-O2"", ""-gnatn"", ""-gnatws"");" & LF
         & "      for Switches (""compiled_program.adb"") use" & LF
         & "        (""-gnat2022"", ""-O1"", ""-gnatws"");" & LF
         & "      for Switches (""compiled_clauses.adb"") use" & LF
         & "        (""-gnat2022"", ""-O1"", ""-gnatn"", ""-gnatws"");" & LF
         & "   end Compiler;" & LF & LF
         & "   package Binder is" & LF
         & "      for Default_Switches (""Ada"") use (""-Es"");" & LF
         & "   end Binder;" & LF & LF
         & "   package Linker is" & LF
         & "      for Default_Switches (""Ada"") use" & LF
         & "        (""-Wl,-z,stack-size=268435456"");" & LF
         & "   end Linker;" & LF & LF
         & "end Program;" & LF));

      Put_Line (Standard_Error,
                "compiled" & Natural'Image (Pred_Count) & " predicates,"
                & Natural'Image (Clauses) & " clauses ("
                & Img (Integer (Tables)) & " fact tables,"
                & Natural'Image (Spark_Count) & " in SPARK),"
                & Natural'Image (Natural (Atom_List.Length)) & " atoms to "
                & Out_Dir);
      if not Build then
         return True;
      end if;
      if not Run_Gprbuild (Compose (Out_Dir, "program.gpr")) then
         Put_Line (Standard_Error, "gprbuild failed");
         return False;
      end if;
      Put_Line (Standard_Error, "built " & Compose (Out_Dir, Exe_Name));
      return True;
   exception
      when E : Ada.Text_IO.Name_Error | Ada.Text_IO.Use_Error =>
         Put_Line (Standard_Error, "cannot write to " & Out_Dir & ": "
                   & Ada.Exceptions.Exception_Message (E));
         return False;
   end Finish;

end Prolog.Compiler;
