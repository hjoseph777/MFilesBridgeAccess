-- Déclaration de la variable 
 DECLARE @NumeroFacture NVARCHAR(100); 
  
 -- Exemple de valeur avec espaces et caractères indésirables 
 SET @NumeroFacture = '%PROPERTY_{PD.InvoiceNo}%'; 
  
 -- Nettoyage : suppression des espaces, des deux-points et des points-virgules 
 SET @NumeroFacture = REPLACE(@NumeroFacture, ' ', ''); 
 SET @NumeroFacture = REPLACE(@NumeroFacture, ';', ''); 
 SET @NumeroFacture = REPLACE(@NumeroFacture, '', ''); 
 SET @NumeroFacture = REPLACE(@NumeroFacture, ')', ''); 
 SET @NumeroFacture = REPLACE(@NumeroFacture, '(', ''); 
  
 -- Affichage du résultat nettoyé 
 SELECT @NumeroFacture AS NumeroFactureClean;
