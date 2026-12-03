module LibraryTest (tests) where

import Data.Either (isLeft)
import Data.Text qualified as Text
import Reasoning.Library qualified as Library
import Test.Tasty (TestTree)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase)

tests :: [TestTree]
tests =
  [ testCase "module names are dotted identifiers" $ do
      assertEqual "plain" (Right "Mathlib") (Library.toText <$> Library.admit "Mathlib")
      assertEqual
        "dotted"
        (Right "Mathlib.Tactic.Ring_2")
        (Library.toText <$> Library.admit "Mathlib.Tactic.Ring_2")
  , testCase "text that could leave the import line is refused" $ do
      assertBool "empty" (isLeft (Library.admit ""))
      assertBool "line break" (isLeft (Library.admit "Mathlib\naxiom"))
      assertBool "space" (isLeft (Library.admit "Mathlib Aesop"))
      assertBool "empty component" (isLeft (Library.admit "Mathlib..Tactic"))
      assertBool "leading digit" (isLeft (Library.admit "1Mathlib"))
      assertBool "path" (isLeft (Library.admit "../Mathlib"))
      assertBool "quoted" (isLeft (Library.admit "«Mathlib»"))
  , testCase "a list is split on commas and spaces without repeats" $
      assertEqual
        "list"
        (Right ["Mathlib", "Aesop", "Mathlib.Tactic"])
        (map Library.toText <$> Library.parse " Mathlib, Aesop Mathlib,,Mathlib.Tactic ")
  , testCase "one bad name refuses the whole list" $
      assertBool "refused" (isLeft (Library.parse "Mathlib, bad-name"))
  , testCase "the number of modules is bounded" $ do
      let names count = Text.unwords ["M" <> Text.pack (show index) | index <- [1 .. count]]
      assertEqual
        "at the limit"
        (Right Library.maxLibraries)
        (length <$> Library.parse (names Library.maxLibraries))
      assertBool "over the limit" (isLeft (Library.parse (names (Library.maxLibraries + 1))))
  ]
