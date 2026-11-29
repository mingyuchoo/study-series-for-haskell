module Main
  ( main
  ) where

import Test.Hspec (hspec)
import Todo.Web.ConfigSpec qualified
import Todo.Web.FormSpec qualified
import Todo.Web.RouteSpec qualified
import Todo.Web.SecuritySpec qualified
import Todo.Web.ViewSpec qualified

main :: IO ()
main = hspec $ do
  Todo.Web.ConfigSpec.spec
  Todo.Web.RouteSpec.spec
  Todo.Web.FormSpec.spec
  Todo.Web.SecuritySpec.spec
  Todo.Web.ViewSpec.spec
