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
  , testCase "a workspace keeps writes to its directory and discards the rest" $ do
      let made = Bubblewrap.workspace (Just "/home/me") "/home/me/work" "/usr/bin/make" ["test"]
      assertBool "no namespace is shared" ("--unshare-all" `elem` made)
      assertBool "no network is shared" ("--share-net" `notElem` made)
      assertBool "read-only root" (["--ro-bind", "/", "/"] `isInfixOf` made)
      assertBool "sockets are hidden" (["--tmpfs", "/run"] `isInfixOf` made)
      assertBool
        "home is overlaid"
        (["--overlay-src", "/home/me", "--tmp-overlay", "/home/me"] `isInfixOf` made)
      assertBool
        "the directory is writable"
        (["--bind", "/home/me/work", "/home/me/work"] `isInfixOf` made)
      assertBool "after the overlay" (elemIndex "--tmp-overlay" made < elemIndex "--bind" made)
      assertEqual "command" ["--", "/usr/bin/make", "test"] (dropWhile (/= "--") made)
      assertBool
        "no overlay without a home"
        ("--tmp-overlay" `notElem` Bubblewrap.workspace Nothing "/w" "/bin/true" [])
  ]
