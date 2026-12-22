with Ada.Containers.Hashed_Maps;
with Ada.Containers.Vectors;
with Ada.Directories;
with Ada.Environment_Variables;
with Ada.Exceptions;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;
with Ada.Unchecked_Deallocation;
with Prolog.Builtins;
with Prolog.Database;       use Prolog.Database;
with Prolog.Errors;         use Prolog.Errors;
with Prolog.Known;
with Prolog.Prelude;
with Prolog.Reader;
with Prolog.Writer;

package body Prolog.Engine is

   subtype LLI is Long_Long_Integer;

   ---------------------------------------------------------------------
   --  Frames: the continuation. A frame is a goal to run and the frame
   --  to continue with afterwards. Frames are never changed once pushed,
   --  so a choicepoint can resume a continuation by its index.
   ---------------------------------------------------------------------

   type Frame_Kind is
     (Call_Goal,    --  run Goal; cut inside it cuts to Cut_B
      Cut_To,       --  cut to choicepoint height Aux
      Soft_Cut,     --  disable the else branch held by choicepoint Aux
      Catch_Exit,   --  Goal of catch/3 exited: deactivate flag cell Aux
      Limit_Exit,   --  goal of call_with_inference_limit/3 exited
      Stop);        --  end of a Run: report a solution

   type Frame is record
      Kind  : Frame_Kind := Stop;
      Goal  : Cell;
      Cut_B : Natural := 0;
      Next  : Natural := 0;
      Aux   : Natural := 0;
   end record;

   package Frame_Vectors is new Ada.Containers.Vectors (Positive, Frame);
   Frames : Frame_Vectors.Vector;
   Cur    : Natural := 0;   --  the frame to run next

   function Push_Frame (Kind : Frame_Kind; Goal : Cell; Cut_B : Natural;
                        Next : Natural; Aux : Natural := 0) return Natural is
   begin
      Frames.Append (Frame'(Kind, Goal, Cut_B, Next, Aux));
      return Natural (Frames.Length);
   end Push_Frame;

   function Push_Call (Goal : Cell; Cut_B : Natural; Next : Natural)
     return Natural is (Push_Frame (Call_Goal, Goal, Cut_B, Next));

   ---------------------------------------------------------------------
   --  Choicepoints
   ---------------------------------------------------------------------

   type CP_Kind is (Clauses, Alt, Catch_Point, Limit, Redo);

   type Choicepoint is record
      Kind        : CP_Kind := Alt;
      Heap_T      : Natural := 0;
      Trail_T     : Natural := 0;
      Frame_T     : Natural := 0;
      Cont        : Natural := 0;
      Goal        : Cell;
      Cut_B       : Natural := 0;
      Pred        : Pred_Access := null;
      Key         : Cell;
      Next_Clause : Clause_Pos := 0;
      Gen         : Natural := 0;
      Catcher     : Cell;
      Recovery    : Cell;
      Flag        : Prolog.Terms.Index := 0;
      State       : LLI := 0;
      Redo_F      : Nondet_Builtin := null;
      Old_Limit   : LLI := 0;
      Old_Owner   : LLI := 0;
   end record;

   package CP_Vectors is new Ada.Containers.Vectors (Positive, Choicepoint);
   CPs   : CP_Vectors.Vector;

   function C_Top return Natural is (Natural (CPs.Length));

   --  The fewest frames since the current Run began (backtracking and
   --  Reset truncate the frame stack). Frames below it belong to callers
   --  outside the run, which hold their indices, so the collector never
   --  moves them.
   Frame_Low : Natural := 0;

   procedure Truncate_Frames (To : Natural) is
   begin
      Frames.Set_Length (Ada.Containers.Count_Type (To));
      if To < Frame_Low then
         Frame_Low := To;
      end if;
   end Truncate_Frames;

   procedure Push_CP (CP : in out Choicepoint) is
   begin
      CP.Heap_T := Heap_Top;
      CP.Trail_T := Trail_Top;
      CP.Frame_T := Natural (Frames.Length);
      CPs.Append (CP);
   end Push_CP;

   procedure Cut (Height : Natural) is
   begin
      if C_Top > Height then
         CPs.Set_Length (Ada.Containers.Count_Type (Height));
      end if;
   end Cut;

   procedure Restore (CP : Choicepoint) is
   begin
      Undo_To (CP.Trail_T);
      Reset_Heap (CP.Heap_T);
      Truncate_Frames (CP.Frame_T);
   end Restore;

   ---------------------------------------------------------------------
   --  Built-in table
   ---------------------------------------------------------------------

   type Builtin_Entry is record
      Det    : Det_Builtin := null;
      Nondet : Nondet_Builtin := null;
   end record;

   type Key_Type is record
      Name  : Atom_Id;
      Arity : Natural;
   end record;

   function Hash (K : Key_Type) return Ada.Containers.Hash_Type is
     (Ada.Containers.Hash_Type'Mod (Natural (K.Name) * 31 + K.Arity));

   package Builtin_Maps is new Ada.Containers.Hashed_Maps
     (Key_Type, Builtin_Entry, Hash, "=");
   Builtins : Builtin_Maps.Map;

   procedure Register (Name : String; Arity : Natural; F : Det_Builtin) is
   begin
      Builtins.Include ((Intern (Name), Arity), (Det => F, Nondet => null));
   end Register;

   procedure Register (Name : String; Arity : Natural; F : Nondet_Builtin) is
   begin
      Builtins.Include ((Intern (Name), Arity), (Det => null, Nondet => F));
   end Register;

   function Is_Builtin (Name : Atom_Id; Arity : Natural) return Boolean is
     (Builtins.Contains ((Name, Arity)));

   A_Call_Limit : constant Atom_Id := Intern ("call_with_inference_limit");
   A_Once       : constant Atom_Id := Intern ("once");
   A_Ignore     : constant Atom_Id := Intern ("ignore");
   A_Forall     : constant Atom_Id := Intern ("forall");
   A_Limit_Ball : constant Atom_Id := Intern ("$inference_limit");

   function Is_Control (Name : Atom_Id; Arity : Natural) return Boolean is
     ((Arity = 2 and then Name in Known.Comma | Known.Semicolon | Known.Arrow
                              | Known.Soft_Arrow | Known.Colon | A_Forall)
      or else (Arity = 0 and then Name in Known.True_A | Known.Fail
                                        | Known.False_A | Known.Cut)
      or else (Arity = 1 and then Name in Known.Not_Provable | A_Once
                                        | A_Ignore)
      or else (Arity >= 1 and then Arity <= 8 and then Name = Known.Call)
      or else (Arity = 3 and then Name in Known.Catch | A_Call_Limit));

   ---------------------------------------------------------------------
   --  Inference limit. The current limit and the choicepoint that set it
   --  live in heap cells, so backtracking restores them like bindings.
   ---------------------------------------------------------------------

   Inferences : LLI := 0;
   Limit_Addr : Prolog.Terms.Index := 0;
   Owner_Addr : Prolog.Terms.Index := 0;

   function Inference_Count return LLI is (Inferences);

   function Current_Limit return LLI is (Get_Cell (Limit_Addr).Ival);

   ---------------------------------------------------------------------
   --  Messages
   ---------------------------------------------------------------------

   procedure Warn (Message : String) is
   begin
      Ada.Text_IO.Flush (Ada.Text_IO.Standard_Output);
      Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error, "Warning: " & Message);
   end Warn;

   function Show (T : Cell) return String is
     (Prolog.Writer.Image (T, (Quoted => True, others => <>)));

   function PI_Of (Name : Atom_Id; Arity : Natural) return Cell is
     (Mk_Pair (Known.Slash, Mk_Atom (Name), Mk_Int (LLI (Arity))));

   ---------------------------------------------------------------------
   --  Clause resolution
   ---------------------------------------------------------------------

   function Try_Interpreted (Goal : Cell; C : Clause_Access; Cut_B : Natural)
     return Boolean;

   function Try_Compiled (Goal : Cell; C : Clause_Access; Cut_B : Natural)
     return Boolean is
      B : Cell;
   begin
      if not C.Code (Goal, C.Code_Index, B) then
         return False;
      end if;
      B := Deref (B);
      if not Is_Atom (B, Known.True_A) then
         Cur := Push_Call (B, Cut_B, Cur);
      end if;
      return True;
   end Try_Compiled;

   function Try_Clause (Goal : Cell; C : Clause_Access; Cut_B : Natural)
     return Boolean is
   begin
      if C.Code /= null then
         return Try_Compiled (Goal, C, Cut_B);
      end if;
      return Try_Interpreted (Goal, C, Cut_B);
   end Try_Clause;

   function Try_Interpreted (Goal : Cell; C : Clause_Access; Cut_B : Natural)
     return Boolean is
      Base : constant Prolog.Terms.Index := New_Vars (C.Term.Vars);
      T    : constant Cell := Load_With (C.Term, Base);
   begin
      if not Unify (Arg (T, 1), Goal) then
         return False;
      end if;
      declare
         B : constant Cell := Deref (Arg (T, 2));
      begin
         if not Is_Atom (B, Known.True_A) then
            Cur := Push_Call (B, Cut_B, Cur);
         end if;
      end;
      return True;
   end Try_Interpreted;

   function Is_Known (P : Pred_Access) return Boolean is
     (P /= null and then (P.Dynamic or else P.Multifile
                          or else P.Defined));

   function Call_User (G : Cell; Name : Atom_Id; Arity : Natural)
     return Boolean is
      P : constant Pred_Access := Find (Name, Arity);
   begin
      if not Is_Known (P) then
         if Unknown_Error then
            Set_Context (Name, Arity);
            Existence_Error ("procedure", PI_Of (Name, Arity));
         end if;
         return False;
      end if;
      declare
         Key : constant Cell :=
           (if Arity > 0 then Key_Of (Deref (Arg (G, 1)))
            else (T => Ref, Addr => 0));
         Gen : constant Natural := Generation;
         I   : constant Clause_Pos := Next_Match (P, First (P), Key, Gen);
         J   : Clause_Pos;
         H   : constant Natural := C_Top;
      begin
         if I = 0 then
            return False;
         end if;
         J := Next_Match (P, Next (P, I), Key, Gen);
         if J /= 0 then
            declare
               CP : Choicepoint :=
                 (Kind => Clauses, Goal => G, Pred => P, Key => Key,
                  Next_Clause => J, Gen => Gen, Cont => Cur, others => <>);
            begin
               Push_CP (CP);
            end;
         end if;
         return Try_Clause (G, Clause_At (P, I), H);
      end;
   end Call_User;

   function Call_Builtin (G : Cell; E : Builtin_Entry; Arity : Natural)
     return Boolean is
      Args : Cell_Array (1 .. Arity);
   begin
      for I in Args'Range loop
         Args (I) := Arg (G, I);
      end loop;
      Set_Context (Name_Of (G), Arity);
      if E.Det /= null then
         return E.Det (Args);
      end if;
      declare
         CP : Choicepoint := (Kind => Redo, Goal => G, Redo_F => E.Nondet,
                              Gen => Generation, Cont => Cur, others => <>);
         K     : Natural;
         State : LLI := 0;
         More  : Boolean;
         OK    : Boolean;
      begin
         Push_CP (CP);
         K := C_Top;
         OK := E.Nondet (Args, State, CP.Gen, More);
         if More then
            CPs (K).State := State;
         else
            Cut (K - 1);
         end if;
         return OK;
      end;
   end Call_Builtin;

   ---------------------------------------------------------------------
   --  One goal
   ---------------------------------------------------------------------

   function Add_Args (G : Cell; Extra : Cell_Array) return Cell is
      X : constant Cell := Deref (G);
   begin
      if X.T = Ref then
         Instantiation;
      elsif not Is_Callable (X) then
         Type_Error ("callable", X);
      end if;
      if Extra'Length = 0 then
         return X;
      end if;
      declare
         N    : constant Natural := Arity_Of (X);
         Args : Cell_Array (1 .. N + Extra'Length);
      begin
         for I in 1 .. N loop
            Args (I) := Arg (X, I);
         end loop;
         Args (N + 1 .. Args'Last) := Extra;
         return Mk_Struct (Name_Of (X), Args);
      end;
   end Add_Args;

   procedure Count_Inference is
   begin
      Inferences := Inferences + 1;
      if Inferences > Current_Limit then
         Throw (Mk_Struct (A_Limit_Ball, (1 => Get_Cell (Owner_Addr))));
      end if;
   end Count_Inference;

   function Is_Transparent (G : Cell) return Boolean is
      Name  : constant Atom_Id := Name_Of (G);
      Arity : constant Natural := Arity_Of (G);
   begin
      case Arity is
         when 0 =>
            return Name = Known.True_A or else Name = Known.Fail
              or else Name = Known.False_A or else Name = Known.Cut;
         when 2 =>
            return Name = Known.Comma or else Name = Known.Semicolon
              or else Name = Known.Arrow or else Name = Known.Soft_Arrow;
         when others =>
            return False;
      end case;
   end Is_Transparent;

   function Call (Goal : Cell; Cut_B : Natural) return Boolean is
      G : constant Cell := Deref (Goal);
   begin
      Clear_Context;
      case G.T is
         when Ref =>
            Set_Context (Known.Call, 1);
            Instantiation;
         when Atm | Str =>
            null;
         when others =>
            Type_Error ("callable", G);
      end case;

      --  Control constructs that a compiler would turn into jumps are not
      --  inferences, so budgets stay close to Scryer's count.
      if not Is_Transparent (G) then
         Count_Inference;
      end if;

      declare
         Name  : constant Atom_Id := Name_Of (G);
         Arity : constant Natural := Arity_Of (G);
      begin
         if Arity = 0 then
            if Name = Known.True_A then
               return True;
            elsif Name = Known.Fail or else Name = Known.False_A then
               return False;
            elsif Name = Known.Cut then
               Cut (Cut_B);
               return True;
            end if;
         elsif Arity = 2 and then Name = Known.Comma then
            Cur := Push_Call (Arg (G, 2), Cut_B, Cur);
            Cur := Push_Call (Arg (G, 1), Cut_B, Cur);
            return True;
         elsif Arity = 2 and then Name = Known.Semicolon then
            declare
               L : constant Cell := Deref (Arg (G, 1));
               H : constant Natural := C_Top;
               CP : Choicepoint := (Kind => Alt, Goal => Arg (G, 2),
                                    Cut_B => Cut_B, Cont => Cur,
                                    others => <>);
            begin
               Push_CP (CP);
               if Is_Struct (L, Known.Arrow, 2) then
                  declare
                     Then_F : constant Natural :=
                       Push_Call (Arg (L, 2), Cut_B, Cur);
                     Cut_F  : constant Natural :=
                       Push_Frame (Cut_To, L, 0, Then_F, H);
                  begin
                     Cur := Push_Call (Arg (L, 1), C_Top, Cut_F);
                  end;
               elsif Is_Struct (L, Known.Soft_Arrow, 2) then
                  declare
                     Then_F : constant Natural :=
                       Push_Call (Arg (L, 2), Cut_B, Cur);
                     Soft_F : constant Natural :=
                       Push_Frame (Soft_Cut, L, 0, Then_F, C_Top);
                  begin
                     Cur := Push_Call (Arg (L, 1), C_Top, Soft_F);
                  end;
               else
                  Cur := Push_Call (L, Cut_B, Cur);
               end if;
               return True;
            end;
         elsif Arity = 2 and then Name = Known.Arrow then
            declare
               H      : constant Natural := C_Top;
               Then_F : constant Natural := Push_Call (Arg (G, 2), Cut_B, Cur);
               Cut_F  : constant Natural := Push_Frame (Cut_To, G, 0, Then_F, H);
            begin
               Cur := Push_Call (Arg (G, 1), H, Cut_F);
               return True;
            end;
         elsif Arity = 2 and then Name = Known.Soft_Arrow then
            declare
               Then_F : constant Natural := Push_Call (Arg (G, 2), Cut_B, Cur);
            begin
               Cur := Push_Call (Arg (G, 1), C_Top, Then_F);
               return True;
            end;
         elsif Arity = 1 and then Name = Known.Not_Provable then
            declare
               H  : constant Natural := C_Top;
               CP : Choicepoint := (Kind => Alt, Goal => Mk_Atom (Known.True_A),
                                    Cut_B => Cut_B, Cont => Cur,
                                    others => <>);
            begin
               Push_CP (CP);
               declare
                  Fail_F : constant Natural :=
                    Push_Call (Mk_Atom (Known.Fail), Cut_B, Cur);
                  Cut_F  : constant Natural :=
                    Push_Frame (Cut_To, G, 0, Fail_F, H);
               begin
                  Cur := Push_Call (Arg (G, 1), C_Top, Cut_F);
               end;
               return True;
            end;
         elsif Arity = 1 and then (Name = A_Once or else Name = A_Ignore) then
            declare
               H : constant Natural := C_Top;
            begin
               if Name = A_Ignore then
                  declare
                     CP : Choicepoint :=
                       (Kind => Alt, Goal => Mk_Atom (Known.True_A),
                        Cut_B => Cut_B, Cont => Cur, others => <>);
                  begin
                     Push_CP (CP);
                  end;
               end if;
               declare
                  Cut_F : constant Natural := Push_Frame (Cut_To, G, 0, Cur, H);
               begin
                  Cur := Push_Call (Arg (G, 1), C_Top, Cut_F);
               end;
               return True;
            end;
         elsif Arity = 2 and then Name = A_Forall then
            --  forall(C, A) is \+ (C, \+ A).
            Cur := Push_Call
              (Mk_Struct (Known.Not_Provable,
                          (1 => Mk_Pair (Known.Comma, Arg (G, 1),
                                         Mk_Struct (Known.Not_Provable,
                                                    (1 => Arg (G, 2)))))),
               Cut_B, Cur);
            return True;
         elsif Arity = 2 and then Name = Known.Colon then
            --  Module qualification: modules are not separate namespaces.
            Cur := Push_Call (Arg (G, 2), Cut_B, Cur);
            return True;
         elsif Name = Known.Call and then Arity in 1 .. 8 then
            declare
               Extra : Cell_Array (1 .. Arity - 1);
            begin
               for I in Extra'Range loop
                  Extra (I) := Arg (G, I + 1);
               end loop;
               Set_Context (Known.Call, Arity);
               Cur := Push_Call (Add_Args (Arg (G, 1), Extra), C_Top, Cur);
               return True;
            end;
         elsif Arity = 3 and then Name = Known.Catch then
            declare
               Flag : constant Cell := New_Var;
               CP   : Choicepoint;
            begin
               Bind (Flag, Mk_Int (1));
               CP := (Kind => Catch_Point, Catcher => Arg (G, 2),
                      Recovery => Arg (G, 3), Flag => Flag.Addr,
                      Cut_B => Cut_B, Cont => Cur, others => <>);
               Push_CP (CP);
               declare
                  Exit_F : constant Natural :=
                    Push_Frame (Catch_Exit, G, 0, Cur, Flag.Addr);
               begin
                  Cur := Push_Call (Arg (G, 1), C_Top, Exit_F);
               end;
               return True;
            end;
         elsif Arity = 3 and then Name = A_Call_Limit then
            declare
               L    : constant Cell := Deref (Arg (G, 2));
               Flag : constant Cell := New_Var;
               CP   : Choicepoint;
               K    : Natural;
            begin
               if L.T = Ref then
                  Instantiation;
               elsif L.T /= Int then
                  Type_Error ("integer", L);
               end if;
               Bind (Flag, Mk_Int (1));
               CP := (Kind => Limit, Goal => Arg (G, 3), Flag => Flag.Addr,
                      Cut_B => Cut_B, Cont => Cur,
                      Old_Limit => Current_Limit,
                      Old_Owner => Get_Cell (Owner_Addr).Ival,
                      others => <>);
               Push_CP (CP);
               K := C_Top;
               declare
                  New_Limit : constant LLI :=
                    (if L.Ival > LLI'Last - Inferences then LLI'Last
                     else Inferences + L.Ival);
               begin
                  if New_Limit < Current_Limit then
                     Set_Cell (Limit_Addr, Mk_Int (New_Limit));
                     Set_Cell (Owner_Addr, Mk_Int (LLI (K)));
                  end if;
               end;
               declare
                  Exit_F : constant Natural :=
                    Push_Frame (Limit_Exit, Arg (G, 3), 0, Cur, K);
               begin
                  Cur := Push_Call (Arg (G, 1), C_Top, Exit_F);
               end;
               return True;
            end;
         end if;

         declare
            Pos : constant Builtin_Maps.Cursor := Builtins.Find ((Name, Arity));
         begin
            if Builtin_Maps.Has_Element (Pos) then
               return Call_Builtin (G, Builtin_Maps.Element (Pos), Arity);
            end if;
         end;
         return Call_User (G, Name, Arity);
      end;
   end Call;

   ---------------------------------------------------------------------
   --  Backtracking and exceptions
   ---------------------------------------------------------------------

   function Backtrack (Base : Natural) return Boolean is
   begin
      loop
         if C_Top <= Base then
            return False;
         end if;
         declare
            K  : constant Natural := C_Top;
            CP : constant Choicepoint := CPs (K);
         begin
            Restore (CP);
            case CP.Kind is
               when Clauses =>
                  declare
                     I : constant Clause_Pos := CP.Next_Clause;
                     J : constant Clause_Pos :=
                       Next_Match (CP.Pred, Next (CP.Pred, I), CP.Key, CP.Gen);
                  begin
                     if J = 0 then
                        Cut (K - 1);
                     else
                        CPs (K).Next_Clause := J;
                     end if;
                     Cur := CP.Cont;
                     if Try_Clause (CP.Goal, Clause_At (CP.Pred, I), K - 1) then
                        return True;
                     end if;
                  end;
               when Alt =>
                  Cut (K - 1);
                  Cur := Push_Call (CP.Goal, CP.Cut_B, CP.Cont);
                  return True;
               when Catch_Point | Limit =>
                  Cut (K - 1);
               when Redo =>
                  declare
                     G     : constant Cell := Deref (CP.Goal);
                     Args  : Cell_Array (1 .. Arity_Of (G));
                     State : LLI := CP.State;
                     More  : Boolean;
                     OK    : Boolean;
                  begin
                     for I in Args'Range loop
                        Args (I) := Arg (G, I);
                     end loop;
                     Cur := CP.Cont;
                     --  Each further answer of a built-in costs one
                     --  inference, so length(L, N) cannot run unbudgeted.
                     Count_Inference;
                     Set_Context (Name_Of (CP.Goal), Args'Length);
                     OK := CP.Redo_F (Args, State, CP.Gen, More);
                     if More then
                        CPs (K).State := State;
                     else
                        Cut (K - 1);
                     end if;
                     if OK then
                        return True;
                     end if;
                  end;
            end case;
         end;
      end loop;
   end Backtrack;

   --  Find a catch/3 (or inference limit) above Base that takes the
   --  pending ball. On success the machine resumes at the recovery goal.
   function Handle_Throw (Base : Natural) return Boolean is
      Ball : Stored := Store (Take_Ball);
   begin
      for K in reverse Base + 1 .. C_Top loop
         declare
            CP : constant Choicepoint := CPs (K);
         begin
            if CP.Kind in Catch_Point | Limit
              and then Get_Cell (CP.Flag).T = Int
              and then Get_Cell (CP.Flag).Ival = 1
            then
               Restore (CP);
               Cut (K - 1);
               declare
                  B : constant Cell := Deref (Load (Ball));
               begin
                  if CP.Kind = Catch_Point then
                     if Unify (CP.Catcher, B) then
                        Free (Ball);
                        Cur := Push_Call (CP.Recovery, CP.Cut_B, CP.Cont);
                        return True;
                     end if;
                     Restore (CP);
                  elsif Is_Struct (B, A_Limit_Ball, 1)
                    and then Deref (Arg (B, 1)).T = Int
                    and then Deref (Arg (B, 1)).Ival = LLI (K)
                  then
                     Free (Ball);
                     Cur := CP.Cont;
                     if Unify (CP.Goal, Mk_Atom (Known.Exceeded)) then
                        return True;
                     end if;
                     return Backtrack (Base);
                  else
                     Restore (CP);
                  end if;
               end;
            end if;
         end;
      end loop;
      --  Nobody here takes it: pass it on.
      declare
         B : constant Cell := Load (Ball);
      begin
         Free (Ball);
         Throw (B);
      end;
   end Handle_Throw;

   ---------------------------------------------------------------------
   --  Garbage collection (see Prolog.Terms). Only at the top of Run's
   --  goal loop, where no Ada variable of the engine holds a cell, and
   --  only above the run's floor. Frames and choicepoints made before
   --  the run began refer only to cells below the floor, so they are not
   --  roots; of the newer frames, only those a continuation can still
   --  reach are (frames are never removed except by backtracking, so
   --  most of a deterministic loop's frames are dead).
   ---------------------------------------------------------------------

   GC_Requested : Boolean := False;   --  garbage_collect/0
   GC_Trace     : Boolean := False;   --  ADAPROLOG_GC_TRACE: one line per collection

   type Flag_Array is array (Positive range <>) of Boolean
     with Pack;
   type Flag_Array_Access is access Flag_Array;
   procedure Free_Flags is new Ada.Unchecked_Deallocation
     (Flag_Array, Flag_Array_Access);

   type Index_Array is array (Natural range <>) of Natural;
   type Index_Array_Access is access Index_Array;
   procedure Free_Indexes is new Ada.Unchecked_Deallocation
     (Index_Array, Index_Array_Access);

   procedure Collect (Floor : Prolog.Terms.Index; Trail_Floor : Natural;
                      Frames0 : Natural) is
      N_Frames : constant Natural := Natural (Frames.Length);
      Reach    : Flag_Array_Access :=
        new Flag_Array'(1 .. Natural'Max (N_Frames, 1) => False);

      procedure Walk (From : Natural) is
         F : Natural := From;
      begin
         while F > 0 and then F <= N_Frames and then not Reach (F) loop
            Reach (F) := True;
            Mark (Frames (F).Goal);
            if Frames (F).Kind = Catch_Exit then
               Mark_Addr (Frames (F).Aux);
            end if;
            F := Frames (F).Next;
         end loop;
      end Walk;
   begin
      GC_Requested := False;
      if GC_Trace then
         Ada.Text_IO.Put (Ada.Text_IO.Standard_Error,
           "% gc: floor" & Floor'Image & " top" & Heap_Top'Image
           & " frames" & N_Frames'Image & " (run's" & Natural'Image (N_Frames - Frames0)
           & ") choicepoints" & C_Top'Image);
      end if;
      Begin_Collect (Floor, Trail_Floor);
      --  Drop the trail entries no choicepoint can undo. Entry I matters to
      --  the newest choicepoint older than it (heap and trail tops grow
      --  with the choicepoint stack), and only for a cell that choicepoint
      --  keeps. A cell at or below the floor is always kept: the caller
      --  of this run may undo it.
      declare
         K : Natural := 0;
      begin
         for I in Trail_Floor + 1 .. Trail_Top loop
            while K < C_Top and then CPs (K + 1).Trail_T < I loop
               K := K + 1;
            end loop;
            declare
               A : constant Prolog.Terms.Index := Trail_Entry_Addr (I);
            begin
               if A > Floor
                 and then (K = 0 or else A > CPs (K).Heap_T)
               then
                  Kill_Trail (I);
               end if;
            end;
         end loop;
      end;
      Mark_Trail;
      --  Every choicepoint and every frame a continuation reaches. Those
      --  older than the run refer only to cells below the floor (which
      --  marking skips), except where backtracking or a cut reached back
      --  past where the run began and pushed new ones at old indices.
      Walk (Cur);
      for K in 1 .. C_Top loop
         declare
            CP : constant Choicepoint := CPs (K);
         begin
            Walk (CP.Cont);
            Mark (CP.Goal);
            Mark (CP.Key);
            Mark (CP.Catcher);
            Mark (CP.Recovery);
            if CP.Flag /= 0 then
               Mark_Addr (CP.Flag);
            end if;
         end;
      end loop;
      Mark_Addr (Limit_Addr);
      Mark_Addr (Owner_Addr);

      Compact;

      --  Frames: keep the reachable ones above Frames0, in order, and
      --  renumber. New (F) is F's new index; for a frame count H (a
      --  choicepoint's Frame_T), New (H) counts the kept frames up to H.
      declare
         New_At : Index_Array_Access :=
           new Index_Array'(0 .. N_Frames - Frames0 => 0);
         D : Natural := Frames0;
         function Renumber (F : Natural) return Natural is
           (if F <= Frames0 then F else Frames0 + New_At (F - Frames0));
      begin
         for F in Frames0 + 1 .. N_Frames loop
            if Reach (F) then
               D := D + 1;
            end if;
            New_At (F - Frames0) := D - Frames0;
         end loop;
         for F in 1 .. Frames0 loop
            if Reach (F) then
               declare
                  Fr : Frame := Frames (F);
               begin
                  Fr.Goal := Forward (Fr.Goal);
                  if Fr.Kind = Catch_Exit then
                     Fr.Aux := Forward_Addr (Fr.Aux);
                  end if;
                  Frames.Replace_Element (F, Fr);
               end;
            end if;
         end loop;
         D := Frames0;
         for F in Frames0 + 1 .. N_Frames loop
            if Reach (F) then
               declare
                  Fr : Frame := Frames (F);
               begin
                  Fr.Goal := Forward (Fr.Goal);
                  if Fr.Kind = Catch_Exit then
                     Fr.Aux := Forward_Addr (Fr.Aux);
                  end if;
                  Fr.Next := Renumber (Fr.Next);
                  D := D + 1;
                  Frames.Replace_Element (D, Fr);
               end;
            end if;
         end loop;
         Frames.Set_Length (Ada.Containers.Count_Type (D));   --  not below Frames0
         Cur := Renumber (Cur);
         for K in 1 .. C_Top loop
            declare
               CP : Choicepoint := CPs (K);
            begin
               CP.Cont := Renumber (CP.Cont);
               CP.Frame_T := Renumber (CP.Frame_T);
               CPs.Replace_Element (K, CP);
            end;
         end loop;
         Free_Indexes (New_At);
      end;
      for K in 1 .. C_Top loop
         declare
            CP : Choicepoint := CPs (K);
         begin
            CP.Heap_T := Forward_Mark (CP.Heap_T);
            CP.Trail_T := Forward_Trail_Mark (CP.Trail_T);
            CP.Goal := Forward (CP.Goal);
            CP.Key := Forward (CP.Key);
            CP.Catcher := Forward (CP.Catcher);
            CP.Recovery := Forward (CP.Recovery);
            if CP.Flag /= 0 then
               CP.Flag := Forward_Addr (CP.Flag);
            end if;
            CPs.Replace_Element (K, CP);
         end;
      end loop;
      Limit_Addr := Forward_Addr (Limit_Addr);
      Owner_Addr := Forward_Addr (Owner_Addr);

      End_Collect;
      Free_Flags (Reach);
      if GC_Trace then
         Ada.Text_IO.Put_Line (Ada.Text_IO.Standard_Error,
           " -> top" & Heap_Top'Image & ", next at" & Natural'Image (GC_Threshold));
      end if;
   end Collect;

   --  Run from the current frame until a Stop frame (a solution, True) or
   --  until no choicepoint above Base is left (False). With Resume, first
   --  backtrack for the next solution.
   function Run_Loop (Base : Natural; Resume : Boolean) return Boolean is
      Started : Boolean := not Resume;
   begin
      loop
         begin
            if not Started then
               Started := True;
               if not Backtrack (Base) then
                  return False;
               end if;
            end if;
            loop
               if GC_Requested
                 or else Heap_Top - Low_Water > Prolog.Terms.Index (GC_Threshold)
               then
                  Collect (Low_Water, Trail_Low_Water, Frame_Low);
               end if;
               declare
                  F : constant Frame := Frames (Cur);
               begin
                  case F.Kind is
                     when Stop =>
                        return True;
                     when Cut_To =>
                        Cut (F.Aux);
                        Cur := F.Next;
                     when Soft_Cut =>
                        if F.Aux <= C_Top then
                           CPs (F.Aux).Goal := Mk_Atom (Known.Fail);
                        end if;
                        Cur := F.Next;
                     when Catch_Exit =>
                        Set_Cell (F.Aux, Mk_Int (0));
                        Cur := F.Next;
                     when Limit_Exit =>
                        declare
                           K  : constant Natural := F.Aux;
                           CP : constant Choicepoint := CPs (K);
                           R  : Atom_Id;
                        begin
                           Cur := F.Next;
                           Set_Cell (Limit_Addr, Mk_Int (CP.Old_Limit));
                           Set_Cell (Owner_Addr, Mk_Int (CP.Old_Owner));
                           if C_Top = K then
                              Cut (K - 1);
                              R := Known.Cut;
                           else
                              Set_Cell (CP.Flag, Mk_Int (0));
                              R := Known.True_A;
                           end if;
                           if not Unify (F.Goal, Mk_Atom (R)) then
                              if not Backtrack (Base) then
                                 return False;
                              end if;
                           end if;
                        end;
                     when Call_Goal =>
                        Cur := F.Next;
                        if not Call (F.Goal, F.Cut_B) then
                           if not Backtrack (Base) then
                              return False;
                           end if;
                        end if;
                  end case;
               end;
            end loop;
         exception
            when Thrown =>
               if not Handle_Throw (Base) then
                  return False;
               end if;
            when Heap_Overflow =>
               Throw (Mk_Struct (Known.Error,
                      (Mk_Struct (Intern ("resource_error"),
                                  (1 => Mk_Atom (Intern ("memory")))),
                       New_Var)));
            when Storage_Error =>
               Throw (Mk_Struct (Known.Error,
                      (Mk_Struct (Intern ("resource_error"),
                                  (1 => Mk_Atom (Intern ("memory")))),
                       New_Var)));
         end;
      end loop;
   end Run_Loop;

   function Run (Base : Natural; Resume : Boolean) return Boolean is
      Outer   : constant Prolog.Terms.Index := Low_Water;
      Outer_T : constant Natural := Trail_Low_Water;
      Outer_F : constant Natural := Frame_Low;
      Result  : Boolean;
      procedure Leave is
      begin
         Set_Low_Water (Prolog.Terms.Index'Min (Outer, Low_Water));
         Set_Trail_Low_Water (Natural'Min (Outer_T, Trail_Low_Water));
         Frame_Low := Natural'Min (Outer_F, Frame_Low);
      end Leave;
   begin
      --  The floors: nothing below the heap top at entry moves, since the
      --  caller may hold such cells, and no trail entry below the trail
      --  top at entry moves, since the caller may undo to it.
      --  Backtracking below them lowers them.
      Set_Low_Water (Heap_Top);
      Set_Trail_Low_Water (Trail_Top);
      Frame_Low := Natural (Frames.Length);
      Result := Run_Loop (Base, Resume);
      Leave;
      return Result;
   exception
      when others =>
         Leave;
         raise;
   end Run;

   ---------------------------------------------------------------------
   --  Entry points
   ---------------------------------------------------------------------

   type Saved_State is record
      Heap_T, Trail_T, Frame_T, CP_T, Cur_F : Natural;
   end record;

   function Save return Saved_State is
     ((Heap_Top, Trail_Top, Natural (Frames.Length), C_Top, Cur));

   procedure Reset (S : Saved_State; Keep_Bindings : Boolean := False) is
   begin
      Cut (S.CP_T);
      if not Keep_Bindings then
         Undo_To (S.Trail_T);
         Reset_Heap (S.Heap_T);
      end if;
      Truncate_Frames (S.Frame_T);
      Cur := S.Cur_F;
   end Reset;

   function Solve (Goal : Cell; On_Solution : Query_Callback) return Natural is
      S     : constant Saved_State := Save;
      Stop_F : constant Natural := Push_Frame (Stop, Goal, 0, 0);
      Count : Natural := 0;
      More  : Boolean := True;
      OK    : Boolean;
   begin
      Cur := Push_Call (Goal, C_Top, Stop_F);
      OK := Run (S.CP_T, False);
      while OK loop
         Count := Count + 1;
         On_Solution (Count, More);
         exit when not More;
         OK := Run (S.CP_T, True);
      end loop;
      Reset (S);
      return Count;
   exception
      when others =>
         Reset (S);
         raise;
   end Solve;

   function Solve_Once (Goal : Cell) return Boolean is
      S    : constant Saved_State := Save;
      Stop_F : constant Natural := Push_Frame (Stop, Goal, 0, 0);
      OK   : Boolean;
   begin
      Cur := Push_Call (Goal, C_Top, Stop_F);
      OK := Run (S.CP_T, False);
      Reset (S, Keep_Bindings => OK);
      return OK;
   exception
      when others =>
         Reset (S);
         raise;
   end Solve_Once;

   ---------------------------------------------------------------------
   --  findall/3, findall/4: a nested run over the same machine.
   ---------------------------------------------------------------------

   package Stored_Vectors is new Ada.Containers.Vectors (Positive, Stored);

   function Collect (Template, Goal : Cell) return Cell_Array is
      S       : constant Saved_State := Save;
      Stop_F  : constant Natural := Push_Frame (Stop, Goal, 0, 0);
      Results : Stored_Vectors.Vector;
      OK      : Boolean;
   begin
      Cur := Push_Call (Goal, C_Top, Stop_F);
      OK := Run (S.CP_T, False);
      while OK loop
         Results.Append (Store (Template));
         OK := Run (S.CP_T, True);
      end loop;
      Reset (S);
      declare
         Items : Cell_Array (1 .. Natural (Results.Length));
      begin
         for I in Items'Range loop
            Items (I) := Load (Results (I));
            declare
               X : Stored := Results (I);
            begin
               Free (X);
            end;
         end loop;
         return Items;
      end;
   exception
      when others =>
         for X of Results loop
            declare
               Y : Stored := X;
            begin
               Free (Y);
            end;
         end loop;
         raise;
   end Collect;

   function BI_Findall (Args : Cell_Array) return Boolean is
      Items : constant Cell_Array := Collect (Args (1), Args (2));
   begin
      return Unify (Args (3), Mk_List (Items, Mk_Atom (Known.Nil)));
   end BI_Findall;

   function BI_Findall_4 (Args : Cell_Array) return Boolean is
      Items : constant Cell_Array := Collect (Args (1), Args (2));
   begin
      return Unify (Args (3), Mk_List (Items, Args (4)));
   end BI_Findall_4;

   ---------------------------------------------------------------------
   --  Database built-ins
   ---------------------------------------------------------------------

   procedure Split_Clause (T : Cell; Head, Body_T : out Cell;
                           Check_Body : Boolean := True) is
      X : constant Cell := Deref (T);
   begin
      if Is_Struct (X, Known.Neck, 2) then
         Head := Deref (Arg (X, 1));
         Body_T := Deref (Arg (X, 2));
      else
         Head := X;
         Body_T := Mk_Atom (Known.True_A);
      end if;
      if Is_Struct (Head, Known.Colon, 2) then
         Head := Deref (Arg (Head, 2));
      end if;
      if Head.T = Ref then
         Instantiation;
      elsif not Is_Callable (Head) then
         Type_Error ("callable", Head);
      end if;
      if Check_Body and then Body_T.T in Int | Flt then
         Type_Error ("callable", Body_T);
      end if;
   end Split_Clause;

   --  A static procedure: a built-in, a library predicate, or one with
   --  clauses that was not declared dynamic (consulted, not asserted).
   --  ISO 8.9: assert, retract and abolish may not change one, and
   --  clause/2 may not look into one.
   function Is_Static (Name : Atom_Id; Arity : Natural) return Boolean is
      P : constant Pred_Access := Find (Name, Arity);
   begin
      return Is_Builtin (Name, Arity) or else Is_Control (Name, Arity)
        or else (P /= null and then not P.Dynamic
                 and then (P.Library or else P.Defined));
   end Is_Static;

   procedure Check_Not_Builtin (Name : Atom_Id; Arity : Natural) is
      --  For consult and declarations, which may (re)define user and
      --  library predicates but not built-ins.
   begin
      if Is_Builtin (Name, Arity) or else Is_Control (Name, Arity) then
         Permission_Error ("modify", "static_procedure", PI_Of (Name, Arity));
      end if;
   end Check_Not_Builtin;

   procedure Check_Modifiable (Name : Atom_Id; Arity : Natural) is
   begin
      if Is_Static (Name, Arity) then
         Permission_Error ("modify", "static_procedure", PI_Of (Name, Arity));
      end if;
   end Check_Modifiable;

   function Assert_Clause (T : Cell; At_End : Boolean) return Boolean is
      Head, Body_T : Cell;
   begin
      Split_Clause (T, Head, Body_T);
      Check_Modifiable (Name_Of (Head), Arity_Of (Head));
      declare
         P : constant Pred_Access := Get (Name_Of (Head), Arity_Of (Head));
      begin
         if not P.Dynamic and then not P.Defined then
            P.Dynamic := True;
         end if;
         Add_Clause (P, Head, Body_T, At_End);
      end;
      return True;
   end Assert_Clause;

   function BI_Assertz (Args : Cell_Array) return Boolean is
     (Assert_Clause (Args (1), True));
   function BI_Asserta (Args : Cell_Array) return Boolean is
     (Assert_Clause (Args (1), False));

   --  The predicate of a clause head, for retract/1 and clause/2.
   function Pred_Of (Head : Cell) return Pred_Access is
   begin
      if Head.T = Ref then
         Instantiation;
      elsif not Is_Callable (Head) then
         Type_Error ("callable", Head);
      end if;
      return Find (Name_Of (Head), Arity_Of (Head));
   end Pred_Of;

   --  retract/1: State is the clause index to try next.
   function BI_Retract (Args : Cell_Array; State : in out LLI; Gen : Natural;
                        More : out Boolean) return Boolean is
      Head, Body_T : Cell;
   begin
      --  A body that is not callable cannot match any clause: fail.
      Split_Clause (Args (1), Head, Body_T, Check_Body => False);
      More := False;
      declare
         P   : constant Pred_Access := Pred_Of (Head);
         Key : constant Cell :=
           (if Head.T = Str then Key_Of (Deref (Arg (Head, 1)))
            else (T => Ref, Addr => 0));
         I   : Clause_Pos;
         Mark : constant Natural := Trail_Top;
      begin
         Check_Modifiable (Name_Of (Head), Arity_Of (Head));
         if P = null then
            return False;
         end if;
         I := (if State = 0 then First (P) else Clause_Pos (State));
         loop
            I := Next_Match (P, I, Key, Gen);
            if I = 0 then
               return False;
            end if;
            declare
               C : constant Clause_Access := Clause_At (P, I);
               T : constant Cell := Load (C.Term);
            begin
               if Unify (Arg (T, 1), Head) and then Unify (Arg (T, 2), Body_T)
               then
                  Erase (C);
                  State := LLI (Next (P, I));
                  More := Next_Match (P, Next (P, I), Key, Gen) /= 0;
                  return True;
               end if;
               Undo_To (Mark);
            end;
            I := Next (P, I);
         end loop;
      end;
   end BI_Retract;

   --  retractall/1: remove every clause whose head unifies with Head. An
   --  unknown predicate becomes an empty dynamic one. Errors name
   --  retract/1, as Scryer's do.
   function BI_Retractall (Args : Cell_Array) return Boolean is
      Head : Cell := Deref (Args (1));
   begin
      Set_Context (Intern ("retract"), 1);
      if Is_Struct (Head, Known.Colon, 2) then
         Head := Deref (Arg (Head, 2));
      end if;
      declare
         P    : constant Pred_Access := Pred_Of (Head);
         Gen  : constant Natural := Generation;
         Mark : constant Natural := Trail_Top;
         Key  : constant Cell :=
           (if Head.T = Str then Key_Of (Deref (Arg (Head, 1)))
            else (T => Ref, Addr => 0));
         I    : Clause_Pos;
      begin
         Check_Modifiable (Name_Of (Head), Arity_Of (Head));
         if P = null then
            Get (Name_Of (Head), Arity_Of (Head)).Dynamic := True;
            return True;
         end if;
         P.Dynamic := True;
         I := First (P);
         loop
            I := Next_Match (P, I, Key, Gen);
            exit when I = 0;
            declare
               C : constant Clause_Access := Clause_At (P, I);
               T : constant Cell := Load (C.Term);
            begin
               if Unify (Arg (T, 1), Head) then
                  Erase (C);
               end if;
               Undo_To (Mark);
            end;
            I := Next (P, I);
         end loop;
      end;
      return True;
   end BI_Retractall;

   function BI_Clause (Args : Cell_Array; State : in out LLI; Gen : Natural;
                       More : out Boolean) return Boolean is
      Head : constant Cell := Deref (Args (1));
      B    : constant Cell := Deref (Args (2));
      P    : Pred_Access;
      I    : Clause_Pos;
      Mark : constant Natural := Trail_Top;
   begin
      More := False;
      if B.T in Int | Flt then
         Type_Error ("callable", B);
      end if;
      P := Pred_Of (Head);
      if Is_Static (Name_Of (Head), Arity_Of (Head)) then
         Permission_Error ("access", "private_procedure",
                           PI_Of (Name_Of (Head), Arity_Of (Head)));
      end if;
      if P = null then
         return False;
      end if;
      declare
         Key : constant Cell :=
           (if Head.T = Str then Key_Of (Deref (Arg (Head, 1)))
            else (T => Ref, Addr => 0));
      begin
         I := (if State = 0 then First (P) else Clause_Pos (State));
         loop
            I := Next_Match (P, I, Key, Gen);
            if I = 0 then
               return False;
            end if;
            declare
               T : constant Cell := Load (Clause_At (P, I).Term);
            begin
               if Unify (Arg (T, 1), Head) and then Unify (Arg (T, 2), B) then
                  State := LLI (Next (P, I));
                  More := Next_Match (P, Next (P, I), Key, Gen) /= 0;
                  return True;
               end if;
               Undo_To (Mark);
            end;
            I := Next (P, I);
         end loop;
      end;
   end BI_Clause;

   function BI_Abolish (Args : Cell_Array) return Boolean is
      PI : constant Cell := Deref (Args (1));
   begin
      if PI.T = Ref then
         Instantiation;
      elsif not Is_Struct (PI, Known.Slash, 2) then
         Type_Error ("predicate_indicator", PI);
      end if;
      declare
         N : constant Cell := Deref (Arg (PI, 1));
         A : constant Cell := Deref (Arg (PI, 2));
      begin
         if N.T = Ref or else A.T = Ref then
            Instantiation;
         elsif N.T /= Atm then
            Type_Error ("atom", N);
         elsif A.T /= Int then
            Type_Error ("integer", A);
         end if;
         Check_Modifiable (N.Atom, Natural (A.Ival));
         declare
            P : constant Pred_Access := Find (N.Atom, Natural (A.Ival));
         begin
            if P /= null then
               --  The procedure ceases to exist (ISO 8.9.4).
               Clear (P);
               P.Dynamic := False;
               P.Multifile := False;
               P.Discontiguous := False;
               P.Defined := False;
            end if;
         end;
      end;
      return True;
   end BI_Abolish;

   --  Apply Action to each Name/Arity in a declaration argument:
   --  a PI, a comma list of PIs, or a list of PIs.
   type Pred_Action is access procedure (P : Pred_Access);

   procedure For_Each_PI (T : Cell; Action : Pred_Action) is
      X : constant Cell := Deref (T);
   begin
      if X.T = Ref then
         Instantiation;
      elsif Is_Struct (X, Known.Comma, 2) then
         For_Each_PI (Arg (X, 1), Action);
         For_Each_PI (Arg (X, 2), Action);
      elsif Is_Struct (X, Known.Dot, 2) then
         For_Each_PI (Arg (X, 1), Action);
         For_Each_PI (Arg (X, 2), Action);
      elsif Is_Atom (X, Known.Nil) then
         null;
      elsif Is_Struct (X, Known.Colon, 2) then
         For_Each_PI (Arg (X, 2), Action);
      elsif Is_Struct (X, Known.Slash, 2) then
         declare
            N : constant Cell := Deref (Arg (X, 1));
            A : constant Cell := Deref (Arg (X, 2));
         begin
            if N.T = Ref or else A.T = Ref then
               Instantiation;
            elsif N.T /= Atm then
               Type_Error ("atom", N);
            elsif A.T /= Int or else A.Ival < 0 then
               Type_Error ("integer", A);
            end if;
            Check_Not_Builtin (N.Atom, Natural (A.Ival));
            Action (Get (N.Atom, Natural (A.Ival)));
         end;
      else
         Type_Error ("predicate_indicator", X);
      end if;
   end For_Each_PI;

   procedure Make_Dynamic (P : Pred_Access) is
   begin
      P.Dynamic := True;
      P.Library := False;
   end Make_Dynamic;

   procedure Make_Multifile (P : Pred_Access) is
   begin
      P.Multifile := True;
      P.Library := False;
   end Make_Multifile;

   procedure Make_Discontiguous (P : Pred_Access) is
   begin
      P.Discontiguous := True;
   end Make_Discontiguous;

   function BI_Dynamic (Args : Cell_Array) return Boolean is
   begin
      For_Each_PI (Args (1), Make_Dynamic'Access);
      return True;
   end BI_Dynamic;

   function BI_Multifile (Args : Cell_Array) return Boolean is
   begin
      For_Each_PI (Args (1), Make_Multifile'Access);
      return True;
   end BI_Multifile;

   function BI_Discontiguous (Args : Cell_Array) return Boolean is
   begin
      For_Each_PI (Args (1), Make_Discontiguous'Access);
      return True;
   end BI_Discontiguous;

   --  current_predicate(Name/Arity): user predicates with live clauses.
   --  State is the index into a snapshot of the predicate table.
   function BI_Current_Predicate
     (Args : Cell_Array; State : in out LLI; Gen : Natural;
      More : out Boolean) return Boolean
   is
      pragma Unreferenced (Gen);
      PI    : constant Cell := Deref (Args (1));
      Preds : constant Pred_Array := All_Preds;
      Mark  : constant Natural := Trail_Top;
      I     : Natural := Natural (State) + 1;
   begin
      More := False;
      if not (PI.T = Ref or else Is_Struct (PI, Known.Slash, 2)) then
         Type_Error ("predicate_indicator", PI);
      end if;
      while I <= Preds'Last loop
         declare
            P : constant Pred_Access := Preds (I);
         begin
            if not P.Library and then Has_Clauses (P) then
               if Unify (PI, PI_Of (P.Name, P.Arity)) then
                  State := LLI (I);
                  More := I < Preds'Last;
                  return True;
               end if;
               Undo_To (Mark);
            end if;
         end;
         I := I + 1;
      end loop;
      return False;
   end BI_Current_Predicate;

   ---------------------------------------------------------------------
   --  Consult
   ---------------------------------------------------------------------

   Loading_File : Atom_Id := Known.Empty;
   Loading_Dir  : Unbounded_String;
   Load_Count   : Natural := 0;
   Load_Mark    : Natural := 0;
   Loading_Library : Boolean := False;
   Last_Pred    : Pred_Access;   --  predicate of the previous clause read

   function Hash_Atom (A : Atom_Id) return Ada.Containers.Hash_Type is
     (Ada.Containers.Hash_Type'Mod (A));
   package Atom_Sets is new Ada.Containers.Hashed_Maps
     (Atom_Id, Boolean, Hash_Atom, "=");

   function Current_File return Atom_Id is (Loading_File);

   Loaded : Atom_Sets.Map;   --  files loaded by use_module/ensure_loaded

   package Cell_Vectors is new Ada.Containers.Vectors (Positive, Stored);

   procedure Add_Program_Clause (T : Cell; Where : String) is
      Head, Body_T : Cell;
   begin
      Split_Clause (T, Head, Body_T);
      Check_Not_Builtin (Name_Of (Head), Arity_Of (Head));
      declare
         P : constant Pred_Access := Get (Name_Of (Head), Arity_Of (Head));
      begin
         if P.Load_Mark = Load_Mark and then P /= Last_Pred
           and then not (P.Discontiguous or else P.Dynamic or else P.Warned
                         or else Loading_Library)
         then
            --  ISO 7.4.3 wants a discontiguous/1 directive here. The clauses
            --  are kept; Scryer would instead drop the earlier ones.
            Warn (Where & ": clauses of " & Show (PI_Of (P.Name, P.Arity))
                  & " are not together (declare discontiguous/1)");
            P.Warned := True;
         end if;
         Last_Pred := P;
         if P.Load_Mark /= Load_Mark then
            if P.Library and then not Loading_Library then
               Clear (P);
               P.Library := False;
            elsif Has_Clauses (P) and then not P.Multifile
              and then not P.Dynamic
            then
               if P.File /= Loading_File then
                  Warn (Show (PI_Of (P.Name, P.Arity))
                        & " redefined by " & Name (Loading_File)
                        & " (was defined in " & Name (P.File) & ")");
               end if;
               Clear (P);
            end if;
            P.Load_Mark := Load_Mark;
            P.File := Loading_File;
            P.Library := Loading_Library;
         end if;
         Add_Clause (P, Head, Body_T);
      end;
   end Add_Program_Clause;

   procedure Run_Directive (Goal : Cell; Where : String) is
      S : constant Saved_State := Save;
   begin
      if not Solve_Once (Goal) then
         Warn (Where & ": goal (directive) failed: " & Show (Goal));
      end if;
      Reset (S);
   exception
      when Thrown =>
         Reset (S);
         Warn (Where & ": " & Ball_Image);
   end Run_Directive;

   function Solve_Once_Reset (Goal : Cell; Where : String) return Boolean is
      S  : constant Saved_State := Save;
      OK : Boolean;
   begin
      OK := Solve_Once (Goal);
      if not OK then
         Warn (Where & ": goal (directive) failed: " & Show (Goal));
      end if;
      Reset (S);
      return OK;
   exception
      when Thrown =>
         Reset (S);
         Warn (Where & ": " & Ball_Image);
         return False;
   end Solve_Once_Reset;

   A_Init      : constant Atom_Id := Intern ("initialization");
   A_DCG       : constant Atom_Id := Intern ("-->");
   A_DCG_Trans : constant Atom_Id := Intern ("dcg_translate_rule");

   procedure Consult_Text (Text : String; Name : String; Library : Boolean) is
      Src        : Prolog.Reader.Source;
      Inits      : Cell_Vectors.Vector;
      Old_File   : constant Atom_Id := Loading_File;
      Old_Mark   : constant Natural := Load_Mark;
      Old_Lib    : constant Boolean := Loading_Library;
      Old_Last   : constant Pred_Access := Last_Pred;
      Old_Quotes : constant Prolog.Reader.Quote_Mode :=
        Prolog.Reader.Double_Quotes;
   begin
      Prolog.Reader.Open (Src, Text, Name);
      Loading_File := Intern (Name);
      Load_Count := Load_Count + 1;
      Load_Mark := Load_Count;
      Loading_Library := Library;
      Last_Pred := null;
      loop
         declare
            S : constant Saved_State := Save;
            R : Prolog.Reader.Read_Result;
         begin
            R := Prolog.Reader.Read (Src);
            exit when R.At_End;
            declare
               T     : constant Cell := Deref (R.Term);
               Line_Image : constant String := R.Line'Image;
               Where : constant String :=
                 Name & ":" & Line_Image (Line_Image'First + 1 .. Line_Image'Last);
            begin
               if (Is_Struct (T, Known.Neck, 1)
                   or else Is_Struct (T, Known.Query, 1))
               then
                  declare
                     D : constant Cell := Deref (Arg (T, 1));
                  begin
                     if Is_Struct (D, A_Init, 1) or else Is_Struct (D, A_Init, 2)
                     then
                        if Initialization_Hook /= null then
                           Initialization_Hook (Arg (D, 1));
                        elsif Run_Initialization then
                           Inits.Append (Store (Arg (D, 1)));
                        end if;
                     else
                        Run_Directive (D, Where);
                     end if;
                  end;
               elsif Is_Struct (T, A_DCG, 2) then
                  declare
                     Out_V : constant Cell := New_Var;
                  begin
                     if Solve_Once (Mk_Pair (A_DCG_Trans, T, Out_V)) then
                        Add_Program_Clause (Out_V, Where);
                     else
                        Warn (Where & ": cannot translate grammar rule");
                     end if;
                  end;
               else
                  Add_Program_Clause (T, Where);
               end if;
            exception
               when Thrown =>
                  Warn (Where & ": " & Ball_Image);
            end;
            Reset (S);
         exception
            when E : Syntax_Error =>
               Reset (S);
               Warn ("syntax error: " & Ada.Exceptions.Exception_Message (E));
         end;
      end loop;
      Loading_File := Old_File;
      Load_Mark := Old_Mark;
      Loading_Library := Old_Lib;
      Last_Pred := Old_Last;
      Prolog.Reader.Double_Quotes := Old_Quotes;
      for I in 1 .. Natural (Inits.Length) loop
         declare
            S : constant Saved_State := Save;
            X : Stored := Inits (I);
         begin
            Run_Directive (Load (X), Name & ": initialization");
            Free (X);
            Reset (S);
         end;
      end loop;
   end Consult_Text;

   function Read_File (Path : String) return String is
      use Ada.Text_IO;
      F      : File_Type;
      Result : Unbounded_String;
   begin
      Open (F, In_File, Path);
      while not End_Of_File (F) loop
         Append (Result, Get_Line (F));
         Append (Result, ASCII.LF);
      end loop;
      Close (F);
      return To_String (Result);
   end Read_File;

   --  Resolve a file spec relative to the loading file's directory, then
   --  the current directory, adding ".pl" if needed.
   function Resolve (Spec : String) return String is
      use type Ada.Directories.File_Kind;
      Dir : constant String := To_String (Loading_Dir);

      function Try (Path : String) return Boolean is
        (Ada.Directories.Exists (Path)
         and then Ada.Directories.Kind (Path) = Ada.Directories.Ordinary_File);

      Absolute : constant Boolean :=
        Spec'Length > 0 and then Spec (Spec'First) = '/';
   begin
      if not Absolute and then Dir /= "" then
         if Try (Dir & "/" & Spec) then
            return Ada.Directories.Full_Name (Dir & "/" & Spec);
         elsif Try (Dir & "/" & Spec & ".pl") then
            return Ada.Directories.Full_Name (Dir & "/" & Spec & ".pl");
         end if;
      end if;
      if Try (Spec) then
         return Ada.Directories.Full_Name (Spec);
      elsif Try (Spec & ".pl") then
         return Ada.Directories.Full_Name (Spec & ".pl");
      end if;
      return "";
   end Resolve;

   procedure Consult (File : String) is
      Path : constant String := Resolve (File);
   begin
      if Path = "" then
         Existence_Error ("source_sink", Mk_Atom (Intern (File)));
      end if;
      declare
         Old_Dir : constant Unbounded_String := Loading_Dir;
      begin
         Loading_Dir := To_Unbounded_String
           (Ada.Directories.Containing_Directory (Path));
         Loaded.Include (Intern (Path), True);
         Consult_Text (Read_File (Path), Path, Library => False);
         Loading_Dir := Old_Dir;
      exception
         when others =>
            Loading_Dir := Old_Dir;
            raise;
      end;
   end Consult;

   function File_Spec (T : Cell) return String is
      X : constant Cell := Deref (T);
   begin
      if X.T = Ref then
         Instantiation;
      elsif X.T = Atm then
         return Name (X.Atom);
      elsif List_Kind (X) = Proper then
         --  A code or char list.
         declare
            R : Unbounded_String;
         begin
            for C of List_Items (X) loop
               if C.T = Atm then
                  Append (R, Name (C.Atom));
               elsif C.T = Int then
                  Append (R, Character'Val (C.Ival mod 256));
               end if;
            end loop;
            return To_String (R);
         end;
      end if;
      Domain_Error ("source_sink", X);
   end File_Spec;

   function Library_Spec (T : Cell) return Boolean is
     (Is_Struct (Deref (T), Known.Library, 1));

   function BI_Consult (Args : Cell_Array) return Boolean is
      X : constant Cell := Deref (Args (1));
   begin
      if List_Kind (X) = Proper and then not Is_Atom (X, Known.Nil)
        and then Deref (Arg (X, 1)).T /= Int
      then
         for F of List_Items (X) loop
            Consult (File_Spec (F));
         end loop;
      elsif not Library_Spec (X) then
         Consult (File_Spec (X));
      end if;
      return True;
   end BI_Consult;

   function BI_Use_Module (Args : Cell_Array) return Boolean is
   begin
      if Library_Spec (Args (1)) then
         return True;   --  the prelude provides the libraries
      end if;
      declare
         Path : constant String := Resolve (File_Spec (Args (1)));
      begin
         if Path = "" then
            Existence_Error ("source_sink", Deref (Args (1)));
         end if;
         if not Loaded.Contains (Intern (Path)) then
            Consult (Path);
         end if;
      end;
      return True;
   end BI_Use_Module;

   function BI_Ignore_Decl (Args : Cell_Array) return Boolean is
      pragma Unreferenced (Args);
   begin
      return True;
   end BI_Ignore_Decl;

   function BI_Halt (Args : Cell_Array) return Boolean is
   begin
      if Args'Length = 1 then
         declare
            C : constant Cell := Deref (Args (1));
         begin
            if C.T = Ref then
               Instantiation;
            elsif C.T /= Int then
               Type_Error ("integer", C);
            end if;
            Exit_Code := Integer (C.Ival);
         end;
      else
         Exit_Code := 0;
      end if;
      raise Halt_Requested;
      return False;
   end BI_Halt;

   function BI_Throw (Args : Cell_Array) return Boolean is
      B : constant Cell := Deref (Args (1));
   begin
      if B.T = Ref then
         Instantiation;
      end if;
      Throw (B);
      return False;
   end BI_Throw;

   ---------------------------------------------------------------------

   --  garbage_collect/0: collect at the next safe point (the top of the
   --  goal loop), which comes before the next goal runs.
   function BI_Garbage_Collect (Args : Cell_Array) return Boolean is
      pragma Unreferenced (Args);
   begin
      GC_Requested := True;
      return True;
   end BI_Garbage_Collect;

   --  statistics(garbage_collection, [Collections, CellsReclaimed])
   --  statistics(inferences, N)
   function BI_Statistics (Args : Cell_Array) return Boolean is
      K : constant Cell := Deref (Args (1));
   begin
      if K.T = Ref then
         Throw (Mk_Struct (Known.Error,
                (Mk_Atom (Intern ("instantiation_error")), New_Var)));
      elsif Is_Atom (K, Intern ("garbage_collection")) then
         declare
            S : constant GC_Stats := Prolog.Terms.Statistics;
         begin
            return Unify (Args (2),
              Mk_List ((Mk_Int (LLI (S.Collections)), Mk_Int (S.Reclaimed)),
                       Mk_Atom (Known.Nil)));
         end;
      elsif Is_Atom (K, Intern ("inferences")) then
         return Unify (Args (2), Mk_Int (Inference_Count));
      end if;
      Throw (Mk_Struct (Known.Error,
             (Mk_Struct (Intern ("domain_error"),
                         (Mk_Atom (Intern ("statistics_key")), K)),
              New_Var)));
   end BI_Statistics;

   procedure Initialize is
   begin
      --  ADAPROLOG_GC_THRESHOLD: cells above the floor before a collection
      --  (tests set it low to collect constantly).
      if Ada.Environment_Variables.Exists ("ADAPROLOG_GC_THRESHOLD") then
         begin
            GC_Threshold := Natural'Value
              (Ada.Environment_Variables.Value ("ADAPROLOG_GC_THRESHOLD"));
         exception
            when Constraint_Error => null;
         end;
      end if;
      GC_Trace := Ada.Environment_Variables.Exists ("ADAPROLOG_GC_TRACE");
      Limit_Addr := New_Var.Addr;
      Owner_Addr := New_Var.Addr;
      Set_Cell (Limit_Addr, Mk_Int (LLI'Last));
      Set_Cell (Owner_Addr, Mk_Int (0));
      Undo_To (0);
      --  Keep the two cells: undoing the trail must not unbind them.
      Set_Cell (Limit_Addr, Mk_Int (LLI'Last));
      Set_Cell (Owner_Addr, Mk_Int (0));

      Register ("findall", 3, BI_Findall'Access);
      Register ("findall", 4, BI_Findall_4'Access);
      Register ("assertz", 1, BI_Assertz'Access);
      Register ("assert", 1, BI_Assertz'Access);
      Register ("asserta", 1, BI_Asserta'Access);
      Register ("retract", 1, BI_Retract'Access);
      Register ("retractall", 1, BI_Retractall'Access);
      Register ("clause", 2, BI_Clause'Access);
      Register ("abolish", 1, BI_Abolish'Access);
      Register ("dynamic", 1, BI_Dynamic'Access);
      Register ("multifile", 1, BI_Multifile'Access);
      Register ("discontiguous", 1, BI_Discontiguous'Access);
      Register ("current_predicate", 1, BI_Current_Predicate'Access);
      Register ("consult", 1, BI_Consult'Access);
      Register ("include", 1, BI_Consult'Access);
      Register ("ensure_loaded", 1, BI_Use_Module'Access);
      Register ("use_module", 1, BI_Use_Module'Access);
      Register ("use_module", 2, BI_Use_Module'Access);
      Register ("module", 2, BI_Ignore_Decl'Access);
      Register ("meta_predicate", 1, BI_Ignore_Decl'Access);
      Register ("halt", 0, BI_Halt'Access);
      Register ("halt", 1, BI_Halt'Access);
      Register ("throw", 1, BI_Throw'Access);
      Register ("garbage_collect", 0, BI_Garbage_Collect'Access);
      Register ("statistics", 2, BI_Statistics'Access);
      Prolog.Builtins.Install;
      Consult_Text (Prolog.Prelude.Text, "prelude", Library => True);
   end Initialize;

end Prolog.Engine;
