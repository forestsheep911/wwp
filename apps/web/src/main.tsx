import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import App from "./App";
import { applyAppearance, readStoredAppearance } from "./cinema/appearance";
import "./styles.css";

const appearance = readStoredAppearance();
applyAppearance(appearance.theme, appearance.skin);

createRoot(document.getElementById("root")!).render(
  <StrictMode>
    <App />
  </StrictMode>
);
