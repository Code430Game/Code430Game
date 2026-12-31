## ADDED Requirements
### Requirement: Shops open on their address
A mapped shop whose building faces more than one street SHALL open on the street named in its address,
when one of the building's street faces is on that street.

#### Scenario: Building between two streets
- **WHEN** a shop's building reaches from one street to another and its address names one of them
- **THEN** its storefront is on that street's side
