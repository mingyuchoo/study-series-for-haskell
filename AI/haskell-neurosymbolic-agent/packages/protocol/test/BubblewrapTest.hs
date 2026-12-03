module BubblewrapTest (tests) where

import Data.List (elemIndex, isInfixOf)
import Data.Text (Text)
import Protocol.Bubblewrap (Confinement (..))
import Protocol.Bubblewrap qualified as Bubblewrap
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

wrapped :: [Text]
wrapped =
  Bubblewrap.arguments
    Confinement {hidden = ["/tmp", "/home/me"], visible = ["/home/me/.elan/toolchains/x"]}
    "/home/me/.elan/toolchains/x/bin/lean"
    ["--json", "--stdin"]

tests :: [TestTree]
tests =
  [ testCase "the command follows the separator unchanged" $
      assertEqual
        "command"
        ["--", "/home/me/.elan/toolchains/x/bin/lean", "--json", "--stdin"]
        (dropWhile (/= "--") wrapped)
  , testCase "every namespace is unshared and the root is read-only" $ do
      assertBool "namespaces" ("--unshare-all" `elem` wrapped)
      assertBool "dies with the parent" ("--die-with-parent" `elem` wrapped)
      assertBool "new session" ("--new-session" `elem` wrapped)
      assertBool "read-only root" (["--ro-bind", "/", "/"] `isInfixOf` wrapped)
  , testCase "hidden directories are covered before visible ones are restored" $ do
      assertBool "home is hidden" (["--tmpfs", "/home/me"] `isInfixOf` wrapped)
      assertBool
        "toolchain is visible"
        ( ["--ro-bind", "/home/me/.elan/toolchains/x", "/home/me/.elan/toolchains/x"]
            `isInfixOf` wrapped
        )
      assertBool
        "order"
        (elemIndex "/home/me" wrapped < elemIndex "/home/me/.elan/toolchains/x" wrapped)
  , testCase "the home directory is a hiding candidate when it is known" $ do
      assertBool "with home" ("/home/me" `elem` Bubblewrap.candidates (Just "/home/me"))
      assertEqual
        "without home"
        ["/tmp", "/var/tmp", "/run", "/mnt", "/media"]
        (Bubblewrap.candidates Nothing)
  , testCase "the command starts in a directory that exists inside the sandbox" $
      assertBool
        "working directory"
        (["--chdir", Bubblewrap.workingDirectory] `isInfixOf` wrapped)
  ]
