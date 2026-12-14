/*
 * NursePoint Academy - editable site settings.
 * Change the values below; no other file needs editing.
 * This file contains NO secrets. Never put Supabase service-role keys or payment secret keys here.
 */
window.NP_CONFIG = {
  configured: true,                  // contact details below are real; contact form and footer links are active
  phone: "08148761209",
  email: "abdulmmagnet@gmail.com",
  location: "Nigeria",               // add a fuller address here if you wish
  currency: "₦",                // Naira sign; used only when an admin has set a price
  // The three supported departments. IDs are used in URLs (?dept=...) and, in Phase 2, in the database.
  departments: {
    "general-nursing": "General Nursing",
    "community-nursing": "Community Nursing",
    "midwifery": "Midwifery"
  },
  social: {                          // paste full URLs; empty = icon links to the Contact page
    facebook: "",
    telegram: "",
    whatsapp: "",
    youtube: ""
  }
};
window.NP_DEPARTMENTS = Object.assign({}, window.NP_CONFIG.departments, { "all": "All Departments" });
