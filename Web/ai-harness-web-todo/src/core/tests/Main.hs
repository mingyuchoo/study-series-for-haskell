module Main (
  main,
) where

import System.IO (hSetEncoding, stderr, stdout, utf8)
import Test.Hspec (hspec)
import Todo.Core.FilterSpec qualified
import Todo.Core.StatusSpec qualified
import Todo.Core.UseCaseSpec qualified
import Todo.Core.ValidationSpec qualified

main :: IO ()
main = do
  hSetEncoding stdout utf8
  hSetEncoding stderr utf8
  hspec $ do
    Todo.Core.StatusSpec.spec
    Todo.Core.ValidationSpec.spec
    Todo.Core.FilterSpec.spec
    Todo.Core.UseCaseSpec.spec
