# frozen_string_literal: true

Flipflop.configure do
  feature :doi_minting,
          default: true,
          description: "Mint DOIs and keep their metadata current at DataCite"
end
