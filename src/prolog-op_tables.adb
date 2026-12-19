package body Prolog.Op_Tables with SPARK_Mode is

   --  The contracts are for the provers; checked at run time the frame
   --  conditions would scan the whole table on every change.
   pragma Assertion_Policy (Ignore);

   function Find (T : Op_Table; Name : Atom_Id; Class : Op_Class)
     return Natural is
   begin
      for I in 1 .. T.Last loop
         pragma Loop_Invariant
           (for all J in 1 .. I - 1 => not Matches (T.Slots (J), Name, Class));
         if Matches (T.Slots (I), Name, Class) then
            return I;
         end if;
      end loop;
      return 0;
   end Find;

   --  Under Valid, a slot that matches is the one Find returns.
   procedure Lemma_Unique (T : Op_Table; I : Positive; Name : Atom_Id;
                           Class : Op_Class)
     with Ghost,
          Pre  => Valid (T) and then I <= T.Last
                  and then Matches (T.Slots (I), Name, Class),
          Post => Find (T, Name, Class) = I
   is
   begin
      null;
   end Lemma_Unique;

   procedure Define
     (T        : in out Op_Table;
      Name     : Atom_Id;
      Priority : Priority_Type;
      Kind     : Op_Type)
   is
      Class : constant Op_Class := Class_Of (Kind);
      K     : constant Natural := Find (T, Name, Class);
      Old   : constant Op_Table := T with Ghost;
   begin
      if K > 0 and then Priority > 0 then
         --  Change an existing operator in place.
         T.Slots (K).Def := (Priority, Kind);
         pragma Assert
           (for all I in 1 .. T.Last =>
              T.Slots (I).Name = Old.Slots (I).Name
              and then T.Slots (I).Class = Old.Slots (I).Class);
         pragma Assert
           (for all N in Atom_Id =>
              (for all C in Op_Class =>
                 Find (T, N, C) = Find (Old, N, C)));

      elsif K > 0 then
         --  Remove it: the last slot moves into its place.
         T.Slots (K) := T.Slots (T.Last);
         T.Last := T.Last - 1;
         pragma Assert
           (for all N in Atom_Id =>
              (for all C in Op_Class =>
                 (if N /= Name or else C /= Class then
                    (if Find (Old, N, C) = Old.Last and then K <= T.Last
                     then Find (T, N, C) = K
                     elsif Find (Old, N, C) > 0
                     then Find (T, N, C) = Find (Old, N, C)
                     else Find (T, N, C) = 0))));

      elsif Priority > 0 then
         --  A new operator goes at the end.
         T.Last := T.Last + 1;
         T.Slots (T.Last) := (Name => Name, Class => Class,
                              Def => (Priority, Kind));
         Lemma_Unique (T, T.Last, Name, Class);
         pragma Assert
           (for all N in Atom_Id =>
              (for all C in Op_Class =>
                 (if N /= Name or else C /= Class
                  then Find (T, N, C) = Find (Old, N, C))));
      end if;
   end Define;

   function All_Ops (T : Op_Table) return Op_List is
      Result : Op_List (1 .. T.Last) := [others => <>];
   begin
      for I in 1 .. T.Last loop
         pragma Loop_Invariant
           (for all J in 1 .. I - 1 =>
              Result (J).Priority > 0
              and then Lookup (T, Result (J).Name, Class_Of (Result (J).Kind))
                       = (Result (J).Priority, Result (J).Kind));
         Lemma_Unique (T, I, T.Slots (I).Name, T.Slots (I).Class);
         Result (I) := (Name     => T.Slots (I).Name,
                        Priority => T.Slots (I).Def.Priority,
                        Kind     => T.Slots (I).Def.Kind);
      end loop;
      return Result;
   end All_Ops;

end Prolog.Op_Tables;
