with Ada.Command_Line;      use Ada.Command_Line;
with Ada.Containers.Indefinite_Vectors;
with Ada.Directories;       use Ada.Directories;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO;           use Ada.Text_IO;
with Prolog.Atoms;          use Prolog.Atoms;
with Prolog.Compiler;
with Prolog.Engine;
with Prolog.Errors;
with Prolog.Reader;
with Prolog.Runtime;
with Prolog.Terms;          use Prolog.Terms;
with Prolog.Writer;

package body Prolog.Main is

   procedure Run (Program : Program_Loader := null;
                  Name    : String := "adaprolog") is


      package String_Vectors is new Ada.Containers.Indefinite_Vectors
        (Positive, String);

      Files : String_Vectors.Vector;
      Goals : String_Vectors.Vector;
      Packs : Unbounded_String;
      Failed : Boolean := False;
      Out_Dir     : Unbounded_String;
      Exe_Name    : Unbounded_String := To_Unbounded_String ("program");
      Runtime_Dir : Unbounded_String;
      Build       : Boolean := True;

      procedure Usage is
      begin
         Put_Line ("usage: " & Name & " [-g GOAL]... [--packs DIR] [--no-init]"
                   & " [file ...]");
         if Program = null then
            Put_Line ("       " & Name & " --compile DIR [-o NAME] [--runtime DIR]"
                      & " [--no-build] [--packs DIR] [file ...]");
         end if;
      end Usage;

      --  Pack entry points under Root, sorted by directory name.
      function Pack_Entries (Root : String) return String_Vectors.Vector is
         package Sorting is new String_Vectors.Generic_Sorting;
         Dirs   : String_Vectors.Vector;
         Result : String_Vectors.Vector;
         Search : Search_Type;
         Item   : Directory_Entry_Type;
      begin
         Start_Search (Search, Root, "", [Directory => True, others => False]);
         while More_Entries (Search) loop
            Get_Next_Entry (Search, Item);
            declare
               N : constant String := Simple_Name (Item);
            begin
               if N /= "." and then N /= ".." then
                  Dirs.Append (Full_Name (Item));
               end if;
            end;
         end loop;
         End_Search (Search);
         Sorting.Sort (Dirs);
         for D of Dirs loop
            if Exists (D & "/main.pl") then
               Result.Append (D & "/main.pl");
            elsif Exists (D & "/load.pl") then
               Result.Append (D & "/load.pl");
            end if;
         end loop;
         return Result;
      end Pack_Entries;

      procedure Load (File : String) is
      begin
         Prolog.Engine.Consult (File);
      exception
         when Prolog.Errors.Thrown =>
            Prolog.Engine.Warn (File & ": " & Prolog.Errors.Ball_Image);
            Failed := True;
      end Load;

      procedure Run_Goal (Text : String) is
         Goal : Cell;
      begin
         Goal := Prolog.Reader.Parse_Text (Text);
         if not Prolog.Engine.Solve_Once (Goal) then
            Prolog.Engine.Warn ("goal failed: " & Text);
            Failed := True;
         end if;
      exception
         when Prolog.Syntax_Error =>
            Prolog.Engine.Warn ("syntax error in goal: "
                                & Prolog.Reader.Last_Error);
            Failed := True;
         when Prolog.Errors.Thrown =>
            Prolog.Engine.Warn ("goal raised exception: "
                                & Prolog.Errors.Ball_Image);
            Failed := True;
      end Run_Goal;

      --  The toplevel: one query per term on standard input.

      use type Prolog.Reader.Var_List_Access;
      Query_Vars : Prolog.Reader.Var_List_Access;

      procedure Show_Solution (N : Positive; More : out Boolean) is
         pragma Unreferenced (N);
         Line  : Unbounded_String;
         Shown : Boolean := False;
      begin
         More := True;
         if Query_Vars /= null then
            for V of Query_Vars.all loop
               declare
                  Var_Name : constant String := Prolog.Atoms.Name (V.Name);
               begin
                  if Var_Name (Var_Name'First) /= '_' then
                     if Shown then
                        Append (Line, ", ");
                     end if;
                     Append (Line, Var_Name & " = "
                             & Prolog.Writer.Image
                                 (V.Value, (Quoted => True, others => <>)));
                     Shown := True;
                  end if;
               end;
            end loop;
         end if;
         Put_Line ((if Shown then To_String (Line) else "true") & " ;");
      end Show_Solution;

      procedure Toplevel is
         Text : Unbounded_String;
      begin
         while not End_Of_File loop
            Append (Text, Get_Line);
            Append (Text, ASCII.LF);
         end loop;
         declare
            Src : Prolog.Reader.Source;
         begin
            Prolog.Reader.Open (Src, To_String (Text) & " ", "user_input");
            loop
               declare
                  R : Prolog.Reader.Read_Result;
                  Count : Natural;
               begin
                  R := Prolog.Reader.Read (Src);
                  exit when R.At_End;
                  Query_Vars := R.Vars;
                  Count := Prolog.Engine.Solve
                    (R.Term, Show_Solution'Unrestricted_Access);
                  Put_Line (if Count = 0 then "false." else "no more.");
               exception
                  when Prolog.Syntax_Error =>
                     Put_Line ("syntax error: " & Prolog.Reader.Last_Error);
                  when Prolog.Errors.Thrown =>
                     Put_Line ("error: " & Prolog.Errors.Ball_Image);
               end;
            end loop;
         end;
      end Toplevel;

      I : Positive := 1;
   begin
      while I <= Argument_Count loop
         declare
            A : constant String := Argument (I);
         begin
            if A = "-g" and then I < Argument_Count then
               I := I + 1;
               Goals.Append (Argument (I));
            elsif A = "--packs" and then I < Argument_Count then
               I := I + 1;
               Packs := To_Unbounded_String (Argument (I));
            elsif A = "--no-init" then
               Prolog.Engine.Run_Initialization := False;
            elsif Program = null and then A = "--compile"
              and then I < Argument_Count
            then
               I := I + 1;
               Out_Dir := To_Unbounded_String (Argument (I));
            elsif Program = null and then A = "-o" and then I < Argument_Count
            then
               I := I + 1;
               Exe_Name := To_Unbounded_String (Argument (I));
            elsif Program = null and then A = "--runtime"
              and then I < Argument_Count
            then
               I := I + 1;
               Runtime_Dir := To_Unbounded_String (Argument (I));
            elsif Program = null and then A = "--no-build" then
               Build := False;
            elsif A = "-h" or else A = "--help" then
               Usage;
               return;
            else
               Files.Append (A);
            end if;
         end;
         I := I + 1;
      end loop;

      Prolog.Engine.Initialize;

      if Program /= null then
         Program.all;
         if Prolog.Engine.Run_Initialization
           and then not Prolog.Runtime.Run_Initialization
         then
            Failed := True;
         end if;
      end if;

      if Length (Out_Dir) > 0 then
         Prolog.Compiler.Start;
      end if;

      if Length (Packs) > 0 then
         for F of Pack_Entries (To_String (Packs)) loop
            Load (F);
         end loop;
      end if;
      for F of Files loop
         Load (F);
      end loop;

      if Length (Out_Dir) > 0 then
         if Failed then
            Put_Line (Standard_Error, "not compiled: the program did not load");
         elsif not Prolog.Compiler.Finish
           (Out_Dir     => To_String (Out_Dir),
            Exe_Name    => To_String (Exe_Name),
            Runtime_Dir =>
              (if Length (Runtime_Dir) > 0 then To_String (Runtime_Dir)
               else Compose (Containing_Directory
                               (Containing_Directory
                                  (Full_Name (Command_Name))), "src")),
            Build       => Build)
         then
            Failed := True;
         end if;
         Set_Exit_Status (if Failed then 1 else 0);
         return;
      end if;

      if Goals.Is_Empty then
         Toplevel;
      else
         for G of Goals loop
            Run_Goal (G);
         end loop;
      end if;
      Set_Exit_Status (if Failed then 1 else 0);
   exception
      when Prolog.Engine.Halt_Requested =>
         Flush;
         Set_Exit_Status (Exit_Status (Prolog.Engine.Exit_Code));
   end Run;

end Prolog.Main;
