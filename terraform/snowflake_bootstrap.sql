-- Run ONCE in a Snowsight worksheet as ACCOUNTADMIN.
-- Creates the service user Terraform logs in as (key-pair auth, no password/MFA).
-- The public key below is safe to share; the private key stays in credentials/ (git-ignored).
USE ROLE ACCOUNTADMIN;

CREATE USER IF NOT EXISTS TERRAFORM_SVC
  TYPE = SERVICE
  COMMENT = 'Terraform automation user'
  DEFAULT_ROLE = ACCOUNTADMIN
  RSA_PUBLIC_KEY = 'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAyMu9NHyKzo++MtSoaZaU1HTfz38Zw1zOwu9j9/u1E+UUIS3xFQGebZOKaduu9iRMwJggNYsObppbETRx9+CVwI2V6lW4uEdyCLPNNV2M8VnVNy9jDDb3DKa7ZNDklwuR83+gNScc+TvDUAuk6clpYYFu9Kqlj0G28QOA7wPGzZFsc2eLZndT+KSvB0pbIDib9jcO/AMAEwJfucYgxEm6ferbwWU2m2240/fiDp1hCzPCHLMMPca0q2Co1mUiJzx9Yv8C91vN08oi0nb7EC3msyOqmAjDnmZXpu5+pWxtFM3kNO42EQznp8hUTnOFJjElfUiJmXLhCIiNk+iQrItrYQIDAQAB';

-- ACCOUNTADMIN is needed because storage integrations require it.
GRANT ROLE ACCOUNTADMIN TO USER TERRAFORM_SVC;

SELECT CURRENT_REGION() AS region;
