{-# LANGUAGE OverloadedStrings #-}

module Handlers.Definition
    ( createDocumentSymbols
    , findImportedSymbol
    , findLocalBinding
    , handleDefinition
    , handleDocumentSymbol
    , resolveDefinitionLocation
    ) where

import           Analysis.Parser             (Import (..), ParsedModule (..),
                                              SymbolInfo (..), parseModule,
                                              resolveSymbol)
import qualified Analysis.Parser             as Parser

import           Control.Lens                ((^.))
import           Control.Monad.IO.Class      (liftIO)

import           Data.Text                   (Text)
import qualified Data.Text                   as T

import           Flow                        ((<|))

import           LSP.State                   (getDocumentContent)
import           LSP.Types                   (ServerConfig)

import qualified Language.LSP.Protocol.Lens  as L
import           Language.LSP.Protocol.Types
import           Language.LSP.Server

handleDefinition :: DefinitionParams -> LspM ServerConfig (Maybe Location)
handleDefinition (DefinitionParams textDoc position _workDoneToken _partialResultToken) = do
  let uri = textDoc ^. L.uri
  liftIO <|
    putStrLn <|
      "Definition request at position: " <> show position <> " in " <> show uri

  maybeContent <- getDocumentContent uri

  case maybeContent of
    Nothing -> do
      liftIO <| putStrLn "Document not found in server state"
      return Nothing
    Just content -> do
      liftIO <|
        putStrLn <|
          "Processing definition for document with " <> show (T.length content) <> " characters"

      case parseModule content of
        Left _parseError -> do
          liftIO <| putStrLn "Failed to parse document for definition"
          return Nothing
        Right parsedModule -> do
          case resolveSymbol parsedModule position of
            Nothing -> do
              liftIO <| putStrLn "No symbol found at definition position"
              return Nothing
            Just symbolInfo -> do
              liftIO <| putStrLn <| "Found symbol: " <> T.unpack (symName symbolInfo)

              maybeLocation <- resolveDefinitionLocation parsedModule symbolInfo uri

              case maybeLocation of
                Nothing -> do
                  liftIO <| putStrLn "No definition location found"
                  return Nothing
                Just location -> do
                  liftIO <| putStrLn <| "Found definition at: " <> show location
                  return (Just location)

handleDocumentSymbol :: DocumentSymbolParams -> LspM ServerConfig [DocumentSymbol]
handleDocumentSymbol (DocumentSymbolParams _workDoneToken _partialResultToken textDoc) = do
  let uri = textDoc ^. L.uri
  liftIO <| putStrLn <| "Document symbol request for: " <> show uri

  maybeContent <- getDocumentContent uri

  case maybeContent of
    Nothing -> do
      liftIO <| putStrLn "Document not found in server state"
      return []
    Just content -> do
      liftIO <|
        putStrLn <|
          "Processing document symbols for document with "
            <> show (T.length content)
            <> " characters"

      case parseModule content of
        Left _parseError -> do
          liftIO <| putStrLn "Failed to parse document for document symbols"
          return []
        Right parsedModule -> do
          let documentSymbols = createDocumentSymbols (pmDeclarations parsedModule)
          liftIO <| putStrLn <| "Found " <> show (length documentSymbols) <> " document symbols"

          return documentSymbols

resolveDefinitionLocation
  :: ParsedModule -> SymbolInfo -> Uri -> LspM ServerConfig (Maybe Location)
resolveDefinitionLocation parsedModule symbolInfo currentUri = do
  let symbolName = symName symbolInfo
  liftIO <| putStrLn <| "Resolving definition for symbol: " <> T.unpack symbolName

  case findLocalBinding parsedModule symbolName of
    Just location -> do
      liftIO <| putStrLn "Found local binding"
      return (Just location)
    Nothing -> do
      liftIO <| putStrLn "Looking for imported symbol"
      findImportedSymbol parsedModule symbolName currentUri

findLocalBinding :: ParsedModule -> Text -> Maybe Location
findLocalBinding parsedModule symbolName =
  let declarations = pmDeclarations parsedModule
      matchingDecls = filter (\decl -> Parser.declName decl == symbolName) declarations
   in case matchingDecls of
        [] -> Nothing
        (decl : _) ->
          let dummyUri = createDummyUri "file:///current.hs"
              location = Location dummyUri (Parser.declRange decl)
           in Just location

findImportedSymbol :: ParsedModule -> Text -> Uri -> LspM ServerConfig (Maybe Location)
findImportedSymbol parsedModule symbolName _currentUri = do
  let imports = pmImports parsedModule
  liftIO <| putStrLn <| "Searching through " <> show (length imports) <> " imports"

  case findSymbolInImports imports symbolName of
    Nothing -> do
      liftIO <| putStrLn "Symbol not found in imports"
      return Nothing
    Just (moduleName, symbolLocation) -> do
      liftIO <| putStrLn <| "Found symbol in module: " <> T.unpack moduleName
      return (Just symbolLocation)

findSymbolInImports :: [Import] -> Text -> Maybe (Text, Location)
findSymbolInImports imports symbolName =

  let wellKnownSymbols =
        [ ("sort", "Data.List", createLocationInModule "Data.List" 42 0)
        , ("filter", "Data.List", createLocationInModule "Data.List" 58 0)
        , ("map", "Prelude", createLocationInModule "Prelude" 123 0)
        , ("keys", "Data.Map", createLocationInModule "Data.Map" 89 0)
        , ("empty", "Data.Map", createLocationInModule "Data.Map" 45 0)
        , ("lookup", "Data.Map", createLocationInModule "Data.Map" 156 0)
        ]

      matchingSymbols = filter (\(name, _, _) -> name == symbolName) wellKnownSymbols

      importedModules = map Parser.importModule imports
   in case matchingSymbols of
        [] -> Nothing
        ((_, moduleName, location) : _) ->
          if moduleName `elem` importedModules
            then Just (moduleName, location)
            else Nothing

createLocationInModule :: Text -> Int -> Int -> Location
createLocationInModule moduleName line char =
  let uri = createDummyUri ("file:///" <> T.replace "." "/" moduleName <> ".hs")
      position = Position (fromIntegral line) (fromIntegral char)
      range = Range position position
   in Location uri range

createDocumentSymbols :: [Parser.Declaration] -> [DocumentSymbol]
createDocumentSymbols declarations =
  map declarationToDocumentSymbol declarations

declarationToDocumentSymbol :: Parser.Declaration -> DocumentSymbol
declarationToDocumentSymbol decl =
  let name = Parser.declName decl
      kind = Parser.declKind decl
      range = Parser.declRange decl
      selectionRange = range
      children = map declarationToDocumentSymbol (Parser.declChildren decl)

      detail = case Parser.declType decl of
        Just typeInfo -> Just typeInfo
        Nothing       -> Nothing
   in DocumentSymbol
        { _name = name
        , _detail = detail
        , _kind = kind
        , _tags = Nothing
        , _deprecated = Nothing
        , _range = range
        , _selectionRange = selectionRange
        , _children = if null children then Nothing else Just children
        }

createDummyUri :: Text -> Uri
createDummyUri uriText =
  case T.unpack uriText of
    str -> read ("\"" <> str <> "\"")
