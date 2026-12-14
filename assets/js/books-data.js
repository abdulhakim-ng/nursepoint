/*
 * DEMONSTRATION CONTENT (PHASE 1 ONLY) - not real books. Temporary sample catalogue so the Featured Books layout can be reviewed.
 * In Phase 5 this file is removed and books are loaded from the Supabase `books` table
 * (published = true), with prices read from the admin-configured read/download price columns.
 * Prices are null here on purpose: prices are shown only when an administrator has set them.
 */
window.NP_BOOKS = [
  { id: "sample-general-nursing", title: "General Nursing", author: "Author to be added", department: "general-nursing",
    description: "Core principles and practice of general nursing care.", coverUrl: null, theme: "navy", icon: "pulse", readPrice: null, downloadPrice: null, isSample: true },
  { id: "sample-community-nursing", title: "Community Nursing", author: "Author to be added", department: "community-nursing",
    description: "Nursing care delivered to families and communities.", coverUrl: null, theme: "gold", icon: "house", readPrice: null, downloadPrice: null, isSample: true },
  { id: "sample-fundamentals", title: "Fundamentals of Nursing", author: "Author to be added", department: "all",
    description: "Foundational concepts and skills for every nursing student.", coverUrl: null, theme: "blue", icon: "steth", readPrice: null, downloadPrice: null, isSample: true },
  { id: "sample-public-health", title: "Public Health Nursing", author: "Author to be added", department: "community-nursing",
    description: "Health promotion and disease prevention at population level.", coverUrl: null, theme: "green", icon: "globe", readPrice: null, downloadPrice: null, isSample: true },
  { id: "sample-midwifery", title: "Midwifery", author: "Author to be added", department: "midwifery",
    description: "Care of women and newborns through pregnancy, labour and the postnatal period.", coverUrl: null, theme: "amber", icon: "heart", readPrice: null, downloadPrice: null, isSample: true }
];
