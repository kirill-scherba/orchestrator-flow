module Outline (outline) where

import Data.Char (isSpace)
import Data.List (dropWhileEnd, intercalate, isPrefixOf, isSuffixOf)

-- Project the two visible levels of a folded editor. Fields stay opaque.
outline :: String -> String
outline input = intercalate "\n" (map unlines (sections meaningful))
  where
    meaningful = attach [] (map (dropWhileEnd isSpace) (lines input))
    attach _ [] = []
    attach pending (line:rest)
      | "    ##" `isPrefixOf` line = attach (line:pending) rest
      | null line || "#" `isPrefixOf` dropWhile isSpace line = attach [] rest
      | isRule line = intercalate "\n" (reverse (line:pending)) : attach [] rest
      | otherwise = line : attach [] rest
    metadata = ["settings:", "experimental:", "opencode:", "git:", "mcp_servers:",
                "notify:", "matrica_board:", "locks:", "projects:", "sources:",
                "statuses:", "defaults:"]
    sections [] = []
    sections (header:rest)
      | indented header = sections rest
      | ":" `isSuffixOf` header && header `notElem` metadata =
          (header : filter isRule block) : sections next
      | otherwise = sections next
      where (block, next) = span indented rest
    indented (c:_) = isSpace c
    indented [] = False
    isRule line = length (takeWhile (== ' ') line) == 4 && ':' `elem` line
