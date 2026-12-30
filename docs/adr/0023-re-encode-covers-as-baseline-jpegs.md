# 0023. Re-encode covers as baseline JPEGs

## Status

Accepted

## Context

Decided while refining #186. Most Hardcover covers are progressive JPEGs, which CrossPoint decodes at one-eighth size, so they look blurred there. Most Inventaire covers are WebP, which CrossPoint cannot show. ADR-0020 embeds covers so that they look right on every reader.

- Option 1: Re-encode through the JPEG module KOReader ships. Works on every platform, but loses a little quality and makes most files larger.
- Option 2: Convert progressive JPEGs losslessly with the transform function in KOReader's JPEG library. Keeps the picture identical, but KOReader does not declare that function, so its Android build does not export it, and it cannot convert WebP.
- Option 3: Convert losslessly where possible and re-encode elsewhere. Best quality per device, at the cost of two paths to test and maintain.

## Decision

We will go with Option 1, at quality 90 with full colour detail (4:4:4) and always decoded in colour. It applies to progressive JPEG and WebP covers that Rebind adds. PNG covers, baseline JPEG covers and covers that came with the book are left as they are.

## Consequences

One path behaves the same on every platform. In a sample of 50 progressive Hardcover covers the files grew by 29% in total. The provider's exact bytes are no longer what is embedded, so covers are recognised as the same by their source address rather than by their bytes.
