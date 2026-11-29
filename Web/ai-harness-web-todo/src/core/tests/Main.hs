module Main
  ( main
  ) where

import Test.Hspec (hspec)
import Todo.Core.FilterSpec qualified
import Todo.Core.StatusSpec qualified
import Todo.Core.UseCaseSpec qualified
import Todo.Core.ValidationSpec qualified

main :: IO ()
main = hspec $ do
  Todo.Core.StatusSpec.spec
  Todo.Core.ValidationSpec.spec
  Todo.Core.FilterSpec.spec
  Todo.Core.UseCaseSpec.spec
