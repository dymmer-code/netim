[
  tools: [
    # Prisma replaces dialyzer. Default mode (hybrid: success typing plus gradual analysis).
    {:dialyzer, false},
    {:prisma, "mix prisma"}
  ]
]
