#!/bin/sh
set -e
cd "$(dirname "$0")"
{
  printf 'extension View {\n  public static let PAGE = ##"""\n'
  cat ../lib/view.html
  printf '\n"""##\n}\n'
} > Sources/HeadroomCore/Run/ViewPage.swift
