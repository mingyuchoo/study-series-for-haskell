#!/usr/bin/env stack
-- stack --resolver lts-24.11 script --package flow

import Flow
import System.IO (BufferMode (NoBuffering), hSetBuffering, stdout)

data BinaryTree a
  = Empty
  | Node a (BinaryTree a) (BinaryTree a)
  deriving (Show, Eq)

preOrder :: BinaryTree a -> [a]
preOrder Empty = []
preOrder (Node value left right) = [value] <> preOrder left <> preOrder right

inOrder :: BinaryTree a -> [a]
inOrder Empty = []
inOrder (Node value left right) = inOrder left <> [value] <> inOrder right

postOrder :: BinaryTree a -> [a]
postOrder Empty = []
postOrder (Node value left right) = postOrder left <> postOrder right <> [value]

levelOrder :: BinaryTree a -> [a]
levelOrder tree = concatMap level [0 .. height tree]
  where
    level n = levelN n tree
    levelN _ Empty = []
    levelN 0 (Node value _ _) = [value]
    levelN n (Node _ left right) = levelN (n - 1) left <> levelN (n - 1) right

height :: BinaryTree a -> Int
height Empty = -1
height (Node _ left right) = 1 + max (height left) (height right)


main :: IO ()
main = do
  hSetBuffering stdout NoBuffering
  let tree =
        Node
          1
          ( Node
              2
              (Node 4 Empty Empty)
              (Node 5 Empty Empty)
          )
          ( Node
              3
              (Node 6 Empty Empty)
              Empty
          )

  print <| preOrder tree
  print <| inOrder tree
  print <| postOrder tree
  print <| levelOrder tree
