module Main
  ( main
  ) where

import Control.Monad (when)
import Data.Set qualified as Set
import HaskellGPT
import System.IO (BufferMode (NoBuffering), hFlush, hSetBuffering, stdout)

main :: IO ()
main = do
  hSetBuffering stdout NoBuffering
  putStrLn "HaskellGPT - Transformer-based Language Model"
  putStrLn "=============================================="
  putStrLn ""

  putStrLn "Loading training data..."
  datasetResult <-
    loadDataset "data/pretraining_data.json" "data/chat_training_data.json" JSON

  case datasetResult of
    Left err -> do
      putStrLn $ "Error loading dataset: " ++ err
      putStrLn "Please ensure data files exist in the data/ directory"
      return ()
    Right dataset -> do
      let pretrainData = datasetPretraining dataset
      let chatData = datasetChatTraining dataset

      putStrLn $ "Loaded " ++ show (length pretrainData) ++ " pretraining examples"
      putStrLn $ "Loaded " ++ show (length chatData) ++ " chat training examples"
      putStrLn ""

      putStrLn "Building vocabulary..."
      let allTexts = pretrainData ++ chatData
      let uniqueWords = processTextForVocab allTexts
      let wordList = Set.toList uniqueWords

      let specialTokens = ["[PAD]", "[UNK]", "[START]", "[END]", "</s>"]
      let fullVocab = specialTokens ++ wordList
      let vocab = newVocab fullVocab

      putStrLn $ "Vocabulary size: " ++ show (vocabSize vocab)
      putStrLn ""

      putStrLn "Initializing model..."
      llm <- createLLM vocab

      putStrLn ""
      putStrLn "Model Configuration:"
      putStrLn $ "  Embedding Dimension: " ++ show embeddingDim
      putStrLn $ "  Hidden Dimension: " ++ show hiddenDim
      putStrLn $ "  Max Sequence Length: " ++ show maxSeqLen
      putStrLn $ "  Number of Transformer Blocks: 3"
      putStrLn $ "  Vocabulary Size: " ++ show (vocabSize vocab)
      putStrLn ""
      putStrLn (networkDescription llm)
      putStrLn ""
      putStrLn $ "Total Parameters: " ++ show (totalParameters llm)
      putStrLn ""

      putStrLn "Before Training Prediction:"
      let testPrompt = "User: Hello"
      let beforePrediction = predict llm testPrompt
      putStrLn $ "  Input: " ++ testPrompt
      putStrLn $ "  Output: " ++ beforePrediction
      putStrLn ""

      putStrLn "Starting Pretraining..."
      putStrLn "======================="
      llmAfterPretrain <- train llm pretrainData 100 0.0005
      putStrLn ""

      putStrLn "Starting Instruction Tuning..."
      putStrLn "=============================="
      llmAfterTuning <- train llmAfterPretrain chatData 100 0.0001
      putStrLn ""

      putStrLn "After Training Prediction:"
      let afterPrediction = predict llmAfterTuning testPrompt
      putStrLn $ "  Input: " ++ testPrompt
      putStrLn $ "  Output: " ++ afterPrediction
      putStrLn ""

      putStrLn "Entering Interactive Mode..."
      putStrLn "============================"
      putStrLn "Type your prompts below. Type 'exit' to quit."
      putStrLn ""
      interactiveLoop llmAfterTuning

createLLM :: Vocab -> IO LLM
createLLM vocab = do
  embeddings <- newEmbeddings vocab

  transformer1 <- newTransformerBlock embeddingDim hiddenDim
  transformer2 <- newTransformerBlock embeddingDim hiddenDim
  transformer3 <- newTransformerBlock embeddingDim hiddenDim

  outputProj <- newOutputProjection embeddingDim (vocabSize vocab)

  let network =
        [ SomeLayer embeddings
        , SomeLayer transformer1
        , SomeLayer transformer2
        , SomeLayer transformer3
        , SomeLayer outputProj
        ]

  return $ newLLM vocab network

interactiveLoop :: LLM -> IO ()
interactiveLoop llm = do
  putStr "User: "
  hFlush stdout
  userInput <- getLine

  when (userInput /= "exit") $ do
    let response = predict llm userInput
    putStrLn $ "Assistant: " ++ response
    putStrLn ""

    interactiveLoop llm
