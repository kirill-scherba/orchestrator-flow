module Outline (outline) where

import Data.Char (isSpace)
import Data.List (dropWhileEnd, intercalate, isPrefixOf, isSuffixOf)

-- Project the two visible levels of a folded editor. Fields stay opaque.
outline :: String -> String
outline input = intercalate "\n" (map unlines (sections meaningful))
  where
    meaningful = [line | raw <- lines input,
                         let line = dropWhileEnd isSpace raw,
                         let body = dropWhile isSpace line,
                         not (null body || "#" `isPrefixOf` body)]
    sections [] = []
    sections (header:rest)
      | indented header = sections rest
      | ":" `isSuffixOf` header && header `notElem` ["statuses:", "defaults:"] =
          (header : filter isRule block) : sections next
      | otherwise = sections next
      where (block, next) = span indented rest
    indented (c:_) = isSpace c
    indented [] = False
    isRule line = length (takeWhile (== ' ') line) == 4 && ':' `elem` line
