package body Prolog.Atom_Tables with SPARK_Mode is

   --  As in the spec: the ghost code and contracts are for the provers.
   pragma Assertion_Policy (Ignore);

   function Hash (S : String) return Hash_Value is
      H : Unsigned_32 := 16#811C_9DC5#;
   begin
      for I in S'Range loop
         pragma Loop_Invariant (H = Hash_Prefix (S, I - S'First));
         H := Step (H, S (I));
      end loop;
      return Hash_Value (H mod Buckets);
   end Hash;

   --  Hash_Prefix looks only at the characters, not at the bounds.
   procedure Lemma_Prefix_Equal (A, B : String; N : Natural)
     with Ghost,
          Pre  => A = B and then N <= A'Length,
          Post => Hash_Prefix (A, N) = Hash_Prefix (B, N),
          Subprogram_Variant => (Decreases => N)
   is
   begin
      if N > 0 then
         Lemma_Prefix_Equal (A, B, N - 1);
         pragma Assert (A (A'First + (N - 1)) = B (B'First + (N - 1)));
      end if;
   end Lemma_Prefix_Equal;

   procedure Lemma_Hash_Equal (A, B : String)
     with Ghost,
          Pre  => A = B,
          Post => Hash (A) = Hash (B)
   is
   begin
      Lemma_Prefix_Equal (A, B, A'Length);
   end Lemma_Hash_Equal;

   --  If no atom with S's hash is named S, no atom at all is.
   procedure Lemma_Absent (T : Atom_Table; S : String)
     with Ghost,
          Pre  => Valid (T)
                  and then (for all K in 1 .. T.Count =>
                              (if T.Hashes (K) = Hash (S)
                               then Raw_Name (T, K) /= S)),
          Post => (for all K in 1 .. T.Count => Raw_Name (T, K) /= S)
   is
   begin
      for K in 1 .. T.Count loop
         pragma Loop_Invariant
           (for all J in 1 .. K - 1 => Raw_Name (T, J) /= S);
         if Raw_Name (T, K) = S then
            Lemma_Hash_Equal (Raw_Name (T, K), S);
            pragma Assert (False);
         end if;
      end loop;
   end Lemma_Absent;

   procedure Lemma_Trans (A, B, C : String)
     with Ghost,
          Pre  => A = B and then B = C,
          Post => A = C
   is
   begin
      null;
   end Lemma_Trans;

   --  Distinct names stay distinct when each is replaced by an equal one.
   procedure Lemma_Still_Distinct (Old, T : Atom_Table)
     with Ghost,
          Pre  => Valid (Old)
                  and then Old.Count <= T.Count
                  and then T.Pool (1 .. T.Top)'Initialized
                  and then (for all K in 1 .. Old.Count => Placed (T, K))
                  and then (for all K in 1 .. Old.Count =>
                              Raw_Name (T, K) = Raw_Name (Old, K)),
          Post => (for all I in 1 .. Old.Count =>
                     (for all J in 1 .. Old.Count =>
                        (if I /= J then Raw_Name (T, I) /= Raw_Name (T, J))))
   is
   begin
      for I in 1 .. Old.Count loop
         pragma Loop_Invariant
           (for all I2 in 1 .. I - 1 =>
              (for all J in 1 .. Old.Count =>
                 (if I2 /= J then Raw_Name (T, I2) /= Raw_Name (T, J))));
         for J in 1 .. Old.Count loop
            pragma Loop_Invariant
              (for all J2 in 1 .. J - 1 =>
                 (if I /= J2 then Raw_Name (T, I) /= Raw_Name (T, J2)));
            if I /= J and then Raw_Name (T, I) = Raw_Name (T, J) then
               --  Old (I) = T (I) = T (J) = Old (J), but Old's are distinct.
               Lemma_Trans (Raw_Name (Old, I), Raw_Name (T, I), Raw_Name (T, J));
               Lemma_Trans (Raw_Name (Old, I), Raw_Name (T, J), Raw_Name (Old, J));
               pragma Assert (False);
            end if;
         end loop;
      end loop;
   end Lemma_Still_Distinct;

   --  A name equal to S differs from every name that differs from S.
   procedure Lemma_New_Distinct (T : Atom_Table; N : Positive; S : String)
     with Ghost,
          Pre  => T.Pool (1 .. T.Top)'Initialized
                  and then N <= T.Count
                  and then (for all K in 1 .. N => Placed (T, K))
                  and then Raw_Name (T, N) = S
                  and then (for all K in 1 .. N - 1 => Raw_Name (T, K) /= S),
          Post => (for all K in 1 .. N - 1 =>
                     Raw_Name (T, K) /= Raw_Name (T, N)
                     and then Raw_Name (T, N) /= Raw_Name (T, K))
   is
   begin
      for K in 1 .. N - 1 loop
         pragma Loop_Invariant
           (for all K2 in 1 .. K - 1 =>
              Raw_Name (T, K2) /= Raw_Name (T, N)
              and then Raw_Name (T, N) /= Raw_Name (T, K2));
         if Raw_Name (T, K) = Raw_Name (T, N) then
            Lemma_Trans (Raw_Name (T, K), Raw_Name (T, N), S);
            pragma Assert (False);
         elsif Raw_Name (T, N) = Raw_Name (T, K) then
            Lemma_Trans (Raw_Name (T, K), Raw_Name (T, N), S);
            pragma Assert (False);
         end if;
      end loop;
   end Lemma_New_Distinct;

   procedure Lemma_Combine (T : Atom_Table; N : Positive)
     with Ghost,
          Pre  => T.Pool (1 .. T.Top)'Initialized
                  and then N <= T.Count
                  and then (for all K in 1 .. N => Placed (T, K))
                  and then (for all I in 1 .. N - 1 =>
                              (for all J in 1 .. N - 1 =>
                                 (if I /= J
                                  then Raw_Name (T, I) /= Raw_Name (T, J))))
                  and then (for all K in 1 .. N - 1 =>
                              Raw_Name (T, K) /= Raw_Name (T, N)
                              and then Raw_Name (T, N) /= Raw_Name (T, K)),
          Post => (for all I in 1 .. N =>
                     (for all J in 1 .. N =>
                        (if I /= J then Raw_Name (T, I) /= Raw_Name (T, J))))
   is
   begin
      null;
   end Lemma_Combine;

   --  In a valid table the atom named S is the only one so named.
   procedure Lemma_Only (T : Atom_Table; Cur : Positive; S : String)
     with Ghost,
          Pre  => Valid (T) and then Cur <= T.Count
                  and then Raw_Name (T, Cur) = S,
          Post => (for all K in 1 .. T.Count =>
                     (Raw_Name (T, K) = S) = (K = Cur))
   is
   begin
      for K in 1 .. T.Count loop
         pragma Loop_Invariant
           (for all K2 in 1 .. K - 1 => (Raw_Name (T, K2) = S) = (K2 = Cur));
         if K /= Cur and then Raw_Name (T, K) = S then
            --  Then T (K) = S = T (Cur), two atoms with one name.
            pragma Assert (S = Raw_Name (T, Cur));
            Lemma_Trans (Raw_Name (T, K), S, Raw_Name (T, Cur));
            pragma Assert (False);
         end if;
      end loop;
   end Lemma_Only;

   procedure Intern
     (T  : in out Atom_Table;
      S  : String;
      Id : out Atom_Index)
   is
      H   : constant Hash_Value := Hash (S);
      Cur : Atom_Index := T.Head (H);
   begin
      --  Walk H's chain, newest atom first.
      while Cur > 0 loop
         pragma Loop_Invariant (Cur <= T.Count and then T.Hashes (Cur) = H);
         pragma Loop_Invariant
           (for all K in Cur + 1 .. T.Count =>
              (if T.Hashes (K) = H then Raw_Name (T, K) /= S));
         pragma Loop_Variant (Decreases => Cur);
         if Raw_Name (T, Cur) = S then
            Lemma_Only (T, Cur, S);
            Id := Cur;
            return;
         end if;
         Cur := T.Next (Cur);
      end loop;
      Lemma_Absent (T, S);

      if T.Count = Max_Atoms or else S'Length > Pool_Size - T.Top then
         pragma Assert (for all K in 1 .. T.Count => Name (T, K) /= S);
         Id := 0;
         return;
      end if;

      declare
         Old  : constant Atom_Table := T with Ghost;
         N    : constant Positive := T.Count + 1;
         From : constant Positive := T.Top + 1;
      begin
         T.Pool (From .. T.Top + S'Length) := Pool_Array (S);
         T.Start (N) := From;
         T.Len (N) := S'Length;
         T.Top := T.Top + S'Length;
         T.Hashes (N) := H;
         T.Next (N) := T.Head (H);
         T.Head (H) := N;
         T.Count := N;
         Id := N;

         pragma Assert (T.Pool (1 .. T.Top)'Initialized);
         pragma Assert
           (for all K in 1 .. Old.Count =>
              Placed (T, K) and then Raw_Name (T, K) = Raw_Name (Old, K));
         pragma Assert (Raw_Name (T, N) = S);
         Lemma_Hash_Equal (Raw_Name (T, N), S);
         pragma Assert (T.Hashes (N) = Hash (Raw_Name (T, N)));

         --  Names stay distinct: the old ones among themselves, and the
         --  new one against each old one.
         Lemma_Still_Distinct (Old, T);
         pragma Assert
           (for all K in 1 .. Old.Count => Raw_Name (T, K) /= S);
         Lemma_New_Distinct (T, N, S);
         Lemma_Combine (T, N);
      end;
   end Intern;

end Prolog.Atom_Tables;
