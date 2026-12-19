--  The command-line front end, shared by adaprolog and by programs the
--  compiler builds.
--
--    [options] [file ...]
--
--    -g GOAL         run GOAL after loading (repeatable); then exit
--    --packs DIR     load every knowledge pack under DIR: each subdirectory
--                    holding a main.pl (preferred) or load.pl
--    --no-init       do not run initialization/1 directives
--    -h, --help
--
--  adaprolog also compiles (see Prolog.Compiler):
--
--    --compile DIR   write the loaded program as Ada to DIR and build it
--    -o NAME         name of the executable (default: program)
--    --runtime DIR   the ada-prolog sources (default: next to bin/)
--    --no-build      only write the Ada sources
--
--  With no -g, queries are read from standard input and every answer is
--  printed.
package Prolog.Main is

   type Program_Loader is access procedure;
   --  Registers a compiled program's predicates (Prolog.Runtime.Define).

   procedure Run (Program : Program_Loader := null;
                  Name    : String := "adaprolog");
   --  Parse the command line and run. Program, if given, is registered
   --  after the prelude and its initialization goals run first. The
   --  process exit status is set.

end Prolog.Main;
