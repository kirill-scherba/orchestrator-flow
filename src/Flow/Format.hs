{-# LANGUAGE OverloadedStrings #-}
module Flow.Format (formatFlow) where

import Control.Monad (unless)
import Data.Char (isAlphaNum)
import Data.Text (Text)
import qualified Data.Text as T
import Flow.Encode (encodeFlow, environmentNames)
import Flow.Parser (parseFlow)
import Flow.Validate (renderIssue)

-- Keep comments and original tokens, which are absent from the JSON form.
-- Compare encoded values using variable names only, never the environment.
formatFlow :: FilePath -> Text -> Either String Text
formatFlow path input = do
    before <- snapshot input
    let output = layout input
    after <- snapshot output
    unless (before == after && layout output == output)
        (Left "Formatting changed the workflow or failed to stabilize")
    pure output
  where
    snapshot source = do
        tree <- parseFlow path source
        let bindings = [(k,k) | k <- environmentNames tree]
        either (Left . unlines . map (renderIssue path source)) Right (encodeFlow bindings tree)

layout :: Text -> Text
layout input = T.unlines (dropWhile T.null (foldr add [] normalized))
  where
    normalized = map (formatLine . T.dropWhileEnd (== '\r')) (T.lines input)
    add "" [] = []
    add "" xs@("":_) = xs
    add x xs = x:xs

formatLine :: Text -> Text
formatLine line
    | T.null body = ""
    | Just doc <- T.stripPrefix "##" body =
        indentation <> "##" <> (if T.null doc || T.isPrefixOf " " doc then doc else " " <> doc)
    | T.isPrefixOf "#" body = line
    | otherwise = indentation <> T.pack (unwords (wordsOutside (T.unpack body)))
  where
    (indentation,body) = T.span (== ' ') line
    keyChar c = c == '_' || isAlphaNum c
    first = T.dropWhile keyChar body
    header = T.isPrefixOf ":" first || (T.isPrefixOf "disabled " body &&
        T.isPrefixOf ":" (T.dropWhile keyChar (T.dropWhile (== ' ') first)))
    assignment = T.isPrefixOf "const " body || T.isPrefixOf "=" (T.dropWhile (== ' ') first)
    -- Each quoted token stays opaque, including escapes and repeated spaces.
    wordsOutside = filter (not . null) . split . scan
    split [] = []
    split xs = let (x,rest) = break (== Nothing) xs
               in concat [s | Just s <- x] : split (drop 1 rest)
    scan [] = []
    scan (' ':xs) = case dropWhile (== ' ') xs of
        rest@(',':_) -> scan rest
        rest -> Nothing : scan rest
    scan ('"':xs) = let (part,rest) = stringBody xs in Just ('"':part) : scan rest
    scan ('-':'>':xs) | header = operator "->" xs
    scan ('&':xs) | header = operator "&" xs
    scan ('=':xs) | assignment = operator "=" xs
    scan (':':xs) | header = Just ":" : Nothing : scan xs
    scan (',':xs) = Just "," : Nothing : scan xs
    scan (x:xs) = Just [x] : scan xs
    operator op xs = Nothing : Just op : Nothing : scan xs
    stringBody [] = ([],[])
    stringBody ('"':xs) = ("\"",xs)
    stringBody ('\\':c:xs) = let (s,rest) = stringBody xs in ('\\':c:s,rest)
    stringBody (c:xs) = let (s,rest) = stringBody xs in (c:s,rest)
