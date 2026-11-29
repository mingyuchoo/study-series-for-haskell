module Main
  ( main
  ) where

import Test.Hspec (hspec)
import Todo.Store.RegressionSpec qualified
import Todo.Store.SqliteSpec qualified

main :: IO ()
main = hspec $ do
  Todo.Store.SqliteSpec.spec
  Todo.Store.RegressionSpec.spec
