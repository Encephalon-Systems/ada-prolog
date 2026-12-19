with Interfaces; use Interfaces;

--  Atom tables as values: names stored once in a byte pool, found through
--  a chained hash table. Prolog.Atoms keeps the one in use.
--
--  SPARK: proved free of run-time errors, with the contract that makes
--  atoms safe to compare by number: after Intern (T, S, Id), Name (T, Id)
--  is S and no other atom is named S. Interning never changes an existing
--  atom's name.
package Prolog.Atom_Tables with SPARK_Mode is

   --  The contracts are for the provers. Checked at run time they would
   --  copy the whole table for every 'Old and compare every pair of names.
   pragma Assertion_Policy (Ignore);

   Max_Atoms : constant := 2 ** 20;
   Pool_Size : constant := 2 ** 25;   --  bytes of atom names
   Buckets   : constant := 2 ** 16;

   subtype Atom_Index is Natural range 0 .. Max_Atoms;   --  0: none
   subtype Pool_Index is Natural range 0 .. Pool_Size;
   type Hash_Value is mod Buckets;

   --  FNV-1a, defined recursively for the proofs.
   function Step (H : Unsigned_32; C : Character) return Unsigned_32 is
     ((H xor Character'Pos (C)) * 16#0100_0193#);

   function Hash_Prefix (S : String; N : Natural) return Unsigned_32 is
     (if N = 0 then 16#811C_9DC5#
      else Step (Hash_Prefix (S, N - 1), S (S'First + (N - 1))))
     with Ghost,
          Pre                => N <= S'Length,
          Subprogram_Variant => (Decreases => N);

   function Hash (S : String) return Hash_Value
     with Post => Hash'Result = Hash_Value (Hash_Prefix (S, S'Length) mod Buckets);

   type Atom_Table is private;

   function Count (T : Atom_Table) return Atom_Index;

   function Valid (T : Atom_Table) return Boolean with Ghost;

   function Name (T : Atom_Table; Id : Positive) return String
     with Pre => Valid (T) and then Id <= Count (T);

   procedure Intern
     (T  : in out Atom_Table;
      S  : String;
      Id : out Atom_Index)
     with Pre  => Valid (T),
          Post => Valid (T)
                  and then Count (T) in Count (T'Old) .. Count (T'Old) + 1
                  and then (for all K in 1 .. Count (T'Old) =>
                              Name (T, K) = Name (T'Old, K))
                  and then (if Id = 0
                            then Count (T) = Count (T'Old)
                                 and then (for all K in 1 .. Count (T) =>
                                             Name (T, K) /= S)
                            else Id <= Count (T)
                                 and then (for all K in 1 .. Count (T) =>
                                             (Name (T, K) = S) = (K = Id)));
   --  The atom named S, added if it is new. Id = 0 only when S is new and
   --  the table is full.

private

   type Index_Array is array (1 .. Max_Atoms) of Natural
     with Relaxed_Initialization;
   type Hash_Array is array (1 .. Max_Atoms) of Hash_Value
     with Relaxed_Initialization;
   type Head_Array is array (Hash_Value) of Atom_Index
     with Default_Component_Value => 0;
   type Pool_Array is array (Positive range <>) of Character
     with Relaxed_Initialization;

   type Atom_Table is record
      Count  : Atom_Index := 0;
      Top    : Pool_Index := 0;     --  pool bytes in use
      Start  : Index_Array;         --  where atom I's name begins
      Len    : Index_Array;
      Hashes : Hash_Array;          --  Hash (name of atom I)
      Next   : Index_Array;         --  next older atom with the same hash
      Head   : Head_Array;          --  newest atom with each hash
      Pool   : Pool_Array (1 .. Pool_Size);
   end record;

   function Count (T : Atom_Table) return Atom_Index is (T.Count);

   function Placed (T : Atom_Table; I : Positive) return Boolean is
     (I <= T.Count
      and then T.Start (I)'Initialized and then T.Len (I)'Initialized
      and then T.Start (I) >= 1 and then T.Len (I) <= T.Top
      and then T.Start (I) - 1 <= T.Top - T.Len (I))
     with Ghost;
   --  Atom I's name lies within the used part of the pool.

   function Raw_Name (T : Atom_Table; I : Positive) return String is
     (String (T.Pool (T.Start (I) .. T.Start (I) + T.Len (I) - 1)))
     with Pre => Placed (T, I)
                 and then T.Pool (1 .. T.Top)'Initialized;

   function Chains_OK (T : Atom_Table) return Boolean is
     ((for all B in Hash_Value =>
         T.Head (B) <= T.Count
         and then (if T.Head (B) > 0
                   then T.Hashes (T.Head (B)) = B
                        and then (for all K in T.Head (B) + 1 .. T.Count =>
                                    T.Hashes (K) /= B)
                   else (for all K in 1 .. T.Count => T.Hashes (K) /= B)))
      and then
      (for all I in 1 .. T.Count =>
         T.Next (I) < I
         and then (if T.Next (I) > 0
                   then T.Hashes (T.Next (I)) = T.Hashes (I))
         and then (for all K in T.Next (I) + 1 .. I - 1 =>
                     T.Hashes (K) /= T.Hashes (I))))
     with Ghost,
          Pre => (for all I in 1 .. T.Count =>
                    T.Hashes (I)'Initialized and then T.Next (I)'Initialized);
   --  Head (B) is the newest atom whose hash is B; Next (I) is the newest
   --  atom older than I with I's hash. So walking a chain from Head visits
   --  every atom with that hash, newest first.

   function Valid (T : Atom_Table) return Boolean is
     (T.Pool (1 .. T.Top)'Initialized
      and then (for all I in 1 .. T.Count =>
                  Placed (T, I)
                  and then T.Hashes (I)'Initialized
                  and then T.Next (I)'Initialized)
      and then (for all I in 1 .. T.Count =>
                  T.Hashes (I) = Hash (Raw_Name (T, I)))
      and then Chains_OK (T)
      and then (for all I in 1 .. T.Count =>
                  (for all J in 1 .. T.Count =>
                     (if I /= J then Raw_Name (T, I) /= Raw_Name (T, J)))));

   function Name (T : Atom_Table; Id : Positive) return String is
     (Raw_Name (T, Id));

end Prolog.Atom_Tables;
